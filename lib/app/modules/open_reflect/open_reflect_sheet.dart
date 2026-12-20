import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox, ScrollDirection;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:smooth_corner/smooth_corner.dart';

import '../../core/constants.dart';
import '../../core/models/reflect_chat.dart';
import '../../core/open_reflect_strings.dart';
import '../../core/services/hive_service.dart';
import '../../core/services/open_reflect/crisis_pre_check.dart';
import '../../core/services/open_reflect/helpline_directory.dart';
import '../../core/services/open_reflect/inference_guard.dart';
import '../../core/services/open_reflect/tts_service.dart';
import '../../core/widgets/app_alert_dialog.dart';
import '../../core/widgets/progressive_edge_blur.dart';
import '../../utils/custom_toast.dart';
import 'controllers/chat_history_controller.dart';
import 'controllers/model_manager_controller.dart';
import 'controllers/open_reflect_controller.dart';
import 'controllers/reflect_settings_controller.dart';
import 'controllers/voice_mode_controller.dart';
import 'open_reflect_binding.dart';
import 'views/reflect_history_drawer.dart';
import 'views/reflect_model_manager_view.dart';
import 'views/reflect_settings_view.dart';
import 'widgets/chat_dashed_icon.dart';
import 'widgets/reflect_breathing_orb.dart';
import 'widgets/reflect_input_bar.dart';
import 'widgets/reflect_message_bubble.dart';
import 'widgets/reflect_palette.dart';
import 'widgets/reflect_support_card.dart';

/// Opens OpenReflect from the Home "+" long-press or More menu: ~90% height,
/// with a smooth non-bouncing slide-up transition.
Future<void> showOpenReflectSheet(BuildContext context) async {
  OpenReflectBinding.ensure();
  Get.find<OpenReflectController>().startNewChat();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: ReflectPalette.modalTransparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28.r)),
    ),
    clipBehavior: Clip.antiAlias,
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 340),
      curve: Curves.easeOutCubic,
      reverseDuration: Duration(milliseconds: 240),
      reverseCurve: Curves.easeInCubic,
    ),
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.9,
      child: ReflectModalSurface(
        colorBuilder: (c) => c.background,
        child: const OpenReflectSheet(),
      ),
    ),
  );
  if (Get.isRegistered<OpenReflectController>()) {
    Get.find<OpenReflectController>().onSheetClosed();
  }
  unawaited(OpenReflectBinding.release());
}

class OpenReflectSheet extends StatefulWidget {
  final bool enableVoiceMode;

  const OpenReflectSheet({super.key, this.enableVoiceMode = false});

  @override
  State<OpenReflectSheet> createState() => _OpenReflectSheetState();
}

class _OpenReflectSheetState extends State<OpenReflectSheet>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final OpenReflectController chat = Get.find<OpenReflectController>();
  final ChatHistoryController history = Get.find<ChatHistoryController>();
  final ModelManagerController models = Get.find<ModelManagerController>();
  final ReflectSettingsController settings =
      Get.find<ReflectSettingsController>();
  final VoiceModeController voice = Get.find<VoiceModeController>();
  final TtsService tts = Get.find<TtsService>();
  final HiveService hive = Get.find<HiveService>();
  final ScrollController _scroll = ScrollController();

  final GlobalKey _sheetStackKey = GlobalKey();
  final GlobalKey _tempButtonKey = GlobalKey();
  final GlobalKey _centerTempIconKey = GlobalKey();

  static const double _scrollDownThreshold = 48.0;

  late final AnimationController _drawerAnim;
  late final AnimationController _tempJumpAnim;

  final RxnString _playingId = RxnString();
  final RxBool _showScrollToBottom = false.obs;
  Worker? _autoScroll;
  Worker? _autoSpeakWorker;
  Worker? _failureScroll;
  Worker? _drawerWorker;
  Worker? _tempWorker;
  Worker? _preloadWorker;
  final RxBool _tempJumping = false.obs;
  final RxDouble _inputBoxHeight = 56.0.obs;
  int _jumpGen = 0;
  int _handledOpenChatVersion = 0;
  int _lastMessageCount = 0;
  bool _wasTemp = false;
  bool _stickToBottom = false;
  bool _scrollSyncScheduled = false;
  double? _lastViewportDim;
  Offset? _jumpFrom;
  Offset? _jumpTo;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _handledOpenChatVersion = chat.openChatVersion;
    _lastMessageCount = chat.session.value?.messages.length ?? 0;
    _wasTemp = chat.isTemporary.value;
    _drawerAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      reverseDuration: const Duration(milliseconds: 220),
      value: chat.drawerOpen.value ? 1.0 : 0.0,
    );
    _tempJumpAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed &&
            mounted &&
            _tempJumping.value) {
          setState(() {
            _tempJumping.value = false;
            _jumpFrom = null;
            _jumpTo = null;
          });
        }
      });
    _drawerWorker = ever<bool>(chat.drawerOpen, (open) {
      if (!mounted) return;
      if (open) FocusManager.instance.primaryFocus?.unfocus();
      _drawerAnim.animateTo(
        open ? 1.0 : 0.0,
        curve: Curves.easeOutCubic,
      );
    });
    _tempWorker = ever<bool>(chat.isTemporary, (isTemp) {
      if (!mounted) return;
      final becameTemp = isTemp && !_wasTemp;
      _wasTemp = isTemp;
      if (!isTemp) {
        _jumpGen++;
        _tempJumpAnim.reset();
        if (_tempJumping.value || _jumpFrom != null || _jumpTo != null) {
          setState(() {
            _tempJumping.value = false;
            _jumpFrom = null;
            _jumpTo = null;
          });
        }
        return;
      }
      if (becameTemp) {
        _startTempIconJump();
      }
    });
    _autoScroll = ever<Object?>(chat.streamingText, (_) {
      if (_stickToBottom) _scrollToEnd(jump: true);
    });
    _autoSpeakWorker =
        ever<ReflectChatSession?>(chat.session, _onSessionChanged);
    _failureScroll = ever<ReflectFailure?>(chat.lastFailure, (f) {
      if (f != null) _scrollToEnd();
    });
    tts.onMissingVoice = (lang) {
      if (lang.startsWith('kn')) {
        CustomToast.showToast(ReflectStrings.kannadaVoiceMissing.tr);
      }
    };
    if (models.hasUsableModel) {
      unawaited(models.ensureLoaded().catchError((_) => false));
    } else {
      _preloadWorker = ever<Object?>(
        models.statuses,
        (_) {
          if (!mounted || !models.hasUsableModel) return;
          _preloadWorker?.dispose();
          _preloadWorker = null;
          unawaited(models.ensureLoaded().catchError((_) => false));
        },
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (chat.isGenerating.value) {
        chat.cancelForClose();
      }
      unawaited(models.releaseModel());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _preloadWorker?.dispose();
    _tempWorker?.dispose();
    _tempJumpAnim.dispose();
    _drawerWorker?.dispose();
    _drawerAnim.dispose();
    _autoScroll?.dispose();
    _autoSpeakWorker?.dispose();
    _failureScroll?.dispose();
    _scroll.dispose();
    tts.onMissingVoice = null;
    super.dispose();
  }

  Offset? _resolveCenter(GlobalKey key) {
    final stackBox =
        _sheetStackKey.currentContext?.findRenderObject() as RenderBox?;
    final targetBox = key.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || targetBox == null || !targetBox.hasSize) {
      return null;
    }
    return stackBox.globalToLocal(
      targetBox.localToGlobal(targetBox.size.center(Offset.zero)),
    );
  }

  void _startTempIconJump() {
    _tempJumpAnim.reset();
    final fromCenter = _resolveCenter(_tempButtonKey);
    if (fromCenter == null) return;
    final generation = ++_jumpGen;

    setState(() {
      _tempJumping.value = true;
      _jumpFrom = fromCenter;
      _jumpTo = null;
    });

    _launchWhenTargetReady(generation, remainingFrames: 4);
  }

  void _launchWhenTargetReady(int generation, {required int remainingFrames}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          generation != _jumpGen ||
          !chat.isTemporary.value) {
        return;
      }
      final toCenter = _resolveCenter(_centerTempIconKey);
      if (toCenter != null) {
        setState(() {
          _jumpTo = toCenter;
        });
        _tempJumpAnim.forward(from: 0);
        return;
      }
      if (remainingFrames > 0) {
        _launchWhenTargetReady(
          generation,
          remainingFrames: remainingFrames - 1,
        );
        return;
      }
      _tempJumpAnim.reset();
      setState(() {
        _tempJumping.value = false;
        _jumpFrom = null;
        _jumpTo = null;
      });
    });
  }

  void _scrollToEnd({bool jump = false}) {
    _stickToBottom = true;
    _showScrollToBottom.value = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || !_stickToBottom) return;
      final max = _scroll.position.maxScrollExtent;
      if (jump) {
        _scroll.jumpTo(max);
      } else {
        _scroll.animateTo(
          max,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _jumpToStart() {
    _stickToBottom = false;
    _showScrollToBottom.value = false;
    if (_scroll.hasClients &&
        SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle &&
        _scroll.offset != 0.0) {
      _scroll.jumpTo(0.0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (_scroll.offset != 0.0) {
        _scroll.jumpTo(0.0);
      }
      _syncScrollToBottomButton();
    });
  }

  void _syncScrollToBottomButton() {
    if (!_scroll.hasClients) {
      if (_showScrollToBottom.value) _showScrollToBottom.value = false;
      return;
    }
    _syncScrollToBottomButtonFromMetrics(_scroll.position);
  }

  void _syncScrollToBottomButtonFromMetrics(ScrollMetrics metrics) {
    final show =
        !_stickToBottom && metrics.extentAfter > _scrollDownThreshold;
    if (_showScrollToBottom.value != show) {
      _showScrollToBottom.value = show;
    }
  }

  void _scheduleScrollSync() {
    if (_scrollSyncScheduled) return;
    _scrollSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollSyncScheduled = false;
      if (mounted) _syncScrollToBottomButton();
    });
  }

  Future<void> _animateToBottom() async {
    if (!_scroll.hasClients) return;
    _stickToBottom = true;
    _showScrollToBottom.value = false;
    for (var pass = 0; pass < 6; pass++) {
      if (!mounted || !_scroll.hasClients || !_stickToBottom) return;
      final remaining = _scroll.position.extentAfter;
      if (remaining <= 2.0) break;
      await _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: Duration(milliseconds: pass == 0 ? 240 : 90),
        curve: pass == 0 ? Curves.easeOutCubic : Curves.easeOut,
      );
    }
  }

  void _onSessionChanged(ReflectChatSession? s) {
    final count = s?.messages.length ?? 0;
    if (_handledOpenChatVersion != chat.openChatVersion) {
      _handledOpenChatVersion = chat.openChatVersion;
      _lastMessageCount = count;
      if (_playingId.value != null) {
        _playingId.value = null;
        unawaited(tts.stop());
      }
      _jumpToStart();
      return;
    }
    final grew = count > _lastMessageCount;
    _lastMessageCount = count;
    _scrollToEnd();
    if (!grew || voice.active.value || !settings.autoSpeak.value) return;
    final last = s!.messages.last;
    if (last.role == ReflectRole.assistant) unawaited(_play(last));
  }

  Future<void> _play(ReflectChatMessage m) async {
    if (_playingId.value == m.id) {
      _playingId.value = null;
      await tts.stop();
      return;
    }
    await tts.stop();
    _playingId.value = m.id;
    await tts.speak(m.text, latinLanguage: settings.latinVoiceLanguage);
    if (_playingId.value == m.id) _playingId.value = null;
  }

  Future<void> _openModelsModal() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await ReflectModelManagerView.showModal(
      context,
      models: models,
      settings: settings,
    );
  }

  Future<bool> _ensureSpeechNotice() async {
    if (hive.openReflectSttNoticeAcknowledged) return true;
    final ok = await showAppAlertDialog<bool>(
      context: context,
      title: ReflectStrings.speechNoticeTitle.tr,
      message: ReflectStrings.speechNoticeBody.tr,
      actionsBuilder: (d) => <AppAlertAction>[
        AppAlertAction(
          label: AppConstants.cancel.tr,
          onPressed: () => Navigator.of(d).pop(false),
        ),
        AppAlertAction(
          label: AppConstants.done.tr,
          isDefault: true,
          onPressed: () => Navigator.of(d).pop(true),
        ),
      ],
    );
    if (ok == true) await hive.setOpenReflectSttNoticeAcknowledged(true);
    return ok == true;
  }

  Future<bool> _ensureModel() async {
    if (!models.hasUsableModel) {
      CustomToast.showToast(ReflectStrings.noModelTitle.tr);
      await _openModelsModal();
      if (!models.hasUsableModel) return false;
    }
    try {
      return await models.ensureLoaded();
    } catch (_) {
      CustomToast.showToast(ReflectStrings.modelLoadFailed.tr);
      return false;
    }
  }

  Future<void> _retry() async {
    if (!await _ensureModel()) return;
    _scrollToEnd();
    await chat.retry();
  }

  Future<void> _send(String text) async {
    // The crisis check needs no model: a crisis message must reach the
    // Support Card even before any model is downloaded.
    if (chat.crisisLocked || OpenReflectCrisisPreCheck.evaluate(text).triggered) {
      await chat.send(text);
      return;
    }
    if (!await _ensureModel()) return;
    await chat.send(text);
  }

  Future<void> _startVoiceMode() async {
    if (!widget.enableVoiceMode) return;
    if (!await _ensureSpeechNotice()) return;
    if (!chat.crisisLocked && !await _ensureModel()) return;
    await tts.stop();
    await voice.start();
    final problem = voice.problemKey.value;
    if (problem != null) CustomToast.showToast(problem.tr);
  }

  Future<void> _changeCountry() async {
    chat.page.value = ReflectPage.settings;
  }

  void _onDrawerDragStart(DragStartDetails _) {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _onDrawerDragUpdate(
    DragUpdateDetails details,
    double drawerWidth,
    double dirSign,
  ) {
    if (drawerWidth <= 0) return;
    final delta = (details.delta.dx * dirSign) / drawerWidth;
    _drawerAnim.value = (_drawerAnim.value + delta).clamp(0.0, 1.0);
  }

  void _onDrawerDragEnd(DragEndDetails details, double dirSign) {
    final vx = (details.primaryVelocity ?? 0.0) * dirSign;
    final bool open;
    if (vx < -280) {
      open = false;
    } else if (vx > 280) {
      open = true;
    } else {
      open = _drawerAnim.value >= 0.5;
    }
    if (open) FocusManager.instance.primaryFocus?.unfocus();
    chat.drawerOpen.value = open;
    // Animate even if drawerOpen.value did not change (e.g. partial drag snap-back).
    _drawerAnim.animateTo(
      open ? 1.0 : 0.0,
      curve: Curves.easeOutCubic,
    );
  }

  void _onDrawerDragCancel() {
    final open = _drawerAnim.value >= 0.5;
    chat.drawerOpen.value = open;
    _drawerAnim.animateTo(
      open ? 1.0 : 0.0,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    final dirSign =
        Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;

    return LayoutBuilder(
      builder: (context, box) {
        final drawerWidth = (box.maxWidth * 0.82).clamp(0.0, 340.0);
        final mainContent = RepaintBoundary(
          child: Obx(() {
            final page = chat.page.value;
            return Column(
              children: [
                _Header(
                  chat: chat,
                  models: models,
                  tempButtonKey: _tempButtonKey,
                  onBack: page == ReflectPage.chat
                      ? null
                      : () => chat.page.value = page == ReflectPage.models
                          ? ReflectPage.settings
                          : ReflectPage.chat,
                ),
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    decoration: BoxDecoration(
                      color:
                          page == ReflectPage.chat ? c.canvas : c.background,
                      borderRadius: page == ReflectPage.chat
                          ? BorderRadius.vertical(top: Radius.circular(24.r))
                          : BorderRadius.zero,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: switch (page) {
                        ReflectPage.chat => _ChatBody(
                            key: const ValueKey('chat'),
                            state: this,
                          ),
                        ReflectPage.settings => ReflectSettingsView(
                            key: const ValueKey('settings'),
                            settings: settings,
                            onOpenModels: () =>
                                chat.page.value = ReflectPage.models,
                          ),
                        ReflectPage.models => ReflectModelManagerView(
                            key: const ValueKey('models'),
                            models: models,
                          ),
                      },
                    ),
                  ),
                ),
              ],
            );
          }),
        );

        return Stack(
          key: _sheetStackKey,
          children: [
            AnimatedBuilder(
              animation: _drawerAnim,
              child: mainContent,
              builder: (context, child) {
                final t = _drawerAnim.value;
                if (t <= 0.001) return child!;
                final scale = 1.0 - (0.06 * t);
                return Transform.scale(
                  scale: scale,
                  alignment: Alignment.center,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22.r * t),
                    child: child,
                  ),
                );
              },
            ),
            // Leading-edge swipe handle to slide the drawer open from chat.
            PositionedDirectional(
              start: 0,
              top: 72.h,
              bottom: 96.h,
              width: 24.w,
              child: Obx(() {
                if (chat.page.value != ReflectPage.chat ||
                    (widget.enableVoiceMode && voice.active.value)) {
                  return const IgnorePointer(child: SizedBox.shrink());
                }
                return AnimatedBuilder(
                  animation: _drawerAnim,
                  builder: (context, child) {
                    return IgnorePointer(
                      ignoring: _drawerAnim.value > 0.05,
                      child: child,
                    );
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragStart: _onDrawerDragStart,
                    onHorizontalDragUpdate: (d) =>
                        _onDrawerDragUpdate(d, drawerWidth, dirSign),
                    onHorizontalDragEnd: (d) => _onDrawerDragEnd(d, dirSign),
                    onHorizontalDragCancel: _onDrawerDragCancel,
                  ),
                );
              }),
            ),
            // Scrim over chat when drawer is open or being dragged.
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _drawerAnim,
                builder: (context, _) {
                  final t = _drawerAnim.value;
                  if (t <= 0.001) return const SizedBox.shrink();
                  return IgnorePointer(
                    ignoring: t <= 0.01,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => chat.drawerOpen.value = false,
                      onHorizontalDragStart: _onDrawerDragStart,
                      onHorizontalDragUpdate: (d) =>
                          _onDrawerDragUpdate(d, drawerWidth, dirSign),
                      onHorizontalDragEnd: (d) => _onDrawerDragEnd(d, dirSign),
                      onHorizontalDragCancel: _onDrawerDragCancel,
                      child: ColoredBox(
                        color: c.drawerScrim.withValues(
                          alpha: c.drawerScrim.a * t,
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  );
                },
              ),
            ),
            // Slidable in-sheet history drawer from the leading edge.
            PositionedDirectional(
              top: 0,
              bottom: 0,
              start: 0,
              width: drawerWidth,
              child: AnimatedBuilder(
                animation: _drawerAnim,
                builder: (context, child) {
                  final t = _drawerAnim.value;
                  final hidden = t <= 0.01;
                  return ExcludeFocus(
                    excluding: hidden,
                    child: IgnorePointer(
                      ignoring: hidden,
                      child: Transform.translate(
                        offset: Offset(dirSign * (t - 1.0) * drawerWidth, 0),
                        child: child,
                      ),
                    ),
                  );
                },
                child: RepaintBoundary(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragStart: _onDrawerDragStart,
                    onHorizontalDragUpdate: (d) =>
                        _onDrawerDragUpdate(d, drawerWidth, dirSign),
                    onHorizontalDragEnd: (d) => _onDrawerDragEnd(d, dirSign),
                    onHorizontalDragCancel: _onDrawerDragCancel,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: BorderDirectional(
                          end: BorderSide(color: c.divider, width: 0.7),
                        ),
                      ),
                      child: Obx(
                        () => ReflectHistoryDrawer(
                          history: history,
                          activeChatId: chat.session.value?.id,
                          blurEnabled: chat.drawerOpen.value,
                          onOpen: chat.openChat,
                          onSettings: () {
                            chat.drawerOpen.value = false;
                            chat.page.value = ReflectPage.settings;
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: Obx(() {
                  if (!_tempJumping.value || _jumpFrom == null) {
                    return const SizedBox.shrink();
                  }
                  return AnimatedBuilder(
                    animation: _tempJumpAnim,
                    builder: (context, _) {
                      final raw = _tempJumpAnim.value;
                      if (raw >= 0.66) return const SizedBox.shrink();
                      final u = (raw / 0.66).clamp(0.0, 1.0);
                      final target = _resolveCenter(_centerTempIconKey) ??
                          _jumpTo ??
                          _jumpFrom!;
                      final s = Curves.easeOutSine.transform(u);
                      final inv = 1.0 - s;
                      final distanceY = (target.dy - _jumpFrom!.dy).abs();
                      final arcLift = (distanceY * 0.22).clamp(22.0, 62.0);
                      final ctrl = Offset(
                        lerpDouble(_jumpFrom!.dx, target.dx, 0.72)!,
                        math.min(_jumpFrom!.dy, target.dy) - arcLift,
                      );
                      final pos = _jumpFrom! * (inv * inv) +
                          ctrl * (2.0 * inv * s) +
                          target * (s * s);
                      final startSize = 19.sp;
                      final endSize = 52.w.clamp(44.0, 64.0);
                      final scale = lerpDouble(
                        startSize / endSize,
                        1.0,
                        Curves.easeInOutSine.transform(u),
                      )!;
                      final currentSize = endSize * scale;
                      final dy = math.max(currentSize / 2 + 2.0, pos.dy);
                      return Stack(
                        children: [
                          Positioned(
                            left: pos.dx - endSize / 2,
                            top: dy - endSize / 2,
                            child: Transform.scale(
                              scale: scale,
                              child: ChatDashedIcon(
                                size: endSize,
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  );
                }),
              ),
            ),
            if (widget.enableVoiceMode)
              Positioned.fill(
                child: Obx(() {
                  if (!voice.active.value) {
                    return const IgnorePointer(child: SizedBox.shrink());
                  }
                  return _VoiceOverlay(voice: voice, color: c.accent);
                }),
              ),
          ],
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  final OpenReflectController chat;
  final ModelManagerController models;
  final GlobalKey tempButtonKey;
  final VoidCallback? onBack;

  const _Header({
    required this.chat,
    required this.models,
    required this.tempButtonKey,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    final dir = Directionality.of(context);
    final double buttonSize = 42.w.clamp(38.0, 48.0);
    final outerRadius = Radius.circular(buttonSize / 2);
    final innerRadius = Radius.circular(8.r);

    return Obx(() {
      final temp = chat.isTemporary.value;
      final page = chat.page.value;
      final hasSession = chat.session.value != null;
      final title = switch (page) {
        ReflectPage.chat => hasSession
            ? (chat.session.value?.title ?? ReflectStrings.openReflect)
            : '',
        ReflectPage.settings => ReflectStrings.reflectSettings.tr,
        ReflectPage.models => ReflectStrings.modelsAndVoices.tr,
      };
      return Padding(
        padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 10.h),
        child: Column(
          children: [
            Container(
              width: 36.w,
              height: 4.h,
              margin: EdgeInsets.only(bottom: 10.h),
              decoration: BoxDecoration(
                color: c.divider,
                borderRadius: BorderRadius.circular(2.r),
              ),
            ),
            Row(
              children: [
                if (onBack != null)
                  _HeaderPillButton(
                    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                    size: buttonSize,
                    color: c.raised,
                    borderRadius: BorderRadius.circular(buttonSize / 2),
                    onTap: onBack!,
                    child: Icon(
                      Icons.arrow_back_rounded,
                      size: 21.sp,
                      color: c.textPrimary.withValues(alpha: 0.9),
                    ),
                  )
                else
                  _HeaderPillButton(
                    tooltip: ReflectStrings.chatHistory.tr,
                    size: buttonSize,
                    color: c.raised,
                    borderRadius: BorderRadius.circular(buttonSize / 2),
                    onTap: () => chat.drawerOpen.toggle(),
                    child: Icon(
                      Icons.more_horiz_rounded,
                      size: 22.sp,
                      color: c.textPrimary.withValues(alpha: 0.9),
                    ),
                  ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10.w),
                    child: title.isNotEmpty
                        ? Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: AppConstants.font,
                              fontSize: 16.5.sp,
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
                if (page == ReflectPage.settings || page == ReflectPage.models)
                  _HeaderPillButton(
                    tooltip: ReflectStrings.privacyTitle.tr,
                    size: buttonSize,
                    color: c.raised,
                    borderRadius: BorderRadius.circular(buttonSize / 2),
                    onTap: () => page == ReflectPage.settings
                        ? ReflectSettingsView.showInfoSheet(context)
                        : ReflectModelManagerView.showInfoSheet(
                            context, models),
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 21.sp,
                      color: c.textPrimary.withValues(alpha: 0.9),
                    ),
                  )
                else if (page == ReflectPage.chat) ...[
                  if (chat.hadCrisis && !chat.crisisLocked) ...[
                    _HeaderPillButton(
                      tooltip: ReflectStrings.getSupport.tr,
                      size: buttonSize,
                      color: c.raised,
                      borderRadius: BorderRadius.circular(buttonSize / 2),
                      onTap: () => unawaited(chat.showSupportAgain()),
                      child: Icon(
                        Icons.favorite_rounded,
                        size: 20.sp,
                        color: c.accent,
                      ),
                    ),
                    SizedBox(width: 6.w),
                  ],
                  _HeaderPillButton(
                    tooltip: ReflectStrings.newChat.tr,
                    size: buttonSize,
                    color: c.raised,
                    borderRadius: BorderRadiusDirectional.only(
                      topStart: outerRadius,
                      bottomStart: outerRadius,
                      topEnd: innerRadius,
                      bottomEnd: innerRadius,
                    ).resolve(dir),
                    onTap: () => chat.startNewChat(temporary: false),
                    child: Icon(
                      Icons.edit_square,
                      size: 19.sp,
                      color: c.textPrimary.withValues(alpha: 0.9),
                    ),
                  ),
                  SizedBox(width: 3.w),
                  _HeaderPillButton(
                    key: tempButtonKey,
                    tooltip: ReflectStrings.temporaryChat.tr,
                    size: buttonSize,
                    color: c.raised,
                    borderRadius: temp
                        ? BorderRadius.circular(buttonSize / 2)
                        : BorderRadiusDirectional.only(
                            topStart: innerRadius,
                            bottomStart: innerRadius,
                            topEnd: outerRadius,
                            bottomEnd: outerRadius,
                          ).resolve(dir),
                    onTap: () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      chat.toggleTemporary();
                    },
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 320),
                      switchInCurve: Curves.easeOutBack,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) {
                        final isClose =
                            child.key == const ValueKey('temp_close');
                        // When entering temporary mode, the outgoing dashed
                        // icon launches via the trajectory overlay instead of
                        // fading inside the button.
                        if (temp && !isClose) {
                          return const SizedBox.shrink();
                        }
                        final turns = isClose
                            ? Tween<double>(begin: -0.375, end: 0.0)
                                .animate(animation)
                            : Tween<double>(begin: 0.25, end: 0.0)
                                .animate(animation);
                        return FadeTransition(
                          opacity: animation,
                          child: RotationTransition(
                            turns: turns,
                            child: ScaleTransition(
                              scale: Tween<double>(begin: 0.5, end: 1.0)
                                  .animate(animation),
                              child: child,
                            ),
                          ),
                        );
                      },
                      child: temp
                          ? Icon(
                              Icons.close_rounded,
                              key: const ValueKey('temp_close'),
                              size: 20.sp,
                              color: c.textPrimary.withValues(alpha: 0.9),
                            )
                          : ChatDashedIcon(
                              key: const ValueKey('temp_dashed'),
                              size: 19.sp,
                              color: c.textPrimary.withValues(alpha: 0.9),
                            ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      );
    });
  }
}

class _HeaderPillButton extends StatelessWidget {
  final String tooltip;
  final double size;
  final Color color;
  final BorderRadius borderRadius;
  final VoidCallback onTap;
  final Widget child;

  const _HeaderPillButton({
    super.key,
    required this.tooltip,
    required this.size,
    required this.color,
    required this.borderRadius,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<BorderRadius?>(
      tween: BorderRadiusTween(end: borderRadius),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, animatedRadius, content) {
        final resolved = animatedRadius ?? borderRadius;
        return Tooltip(
          message: tooltip,
          child: Material(
            color: color,
            borderRadius: resolved,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              borderRadius: resolved,
              child: content,
            ),
          ),
        );
      },
      child: SizedBox(
        width: size,
        height: size,
        child: Center(child: child),
      ),
    );
  }
}

class _ChatBody extends StatelessWidget {
  final _OpenReflectSheetState state;
  const _ChatBody({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    final chat = state.chat;
    final settings = state.settings;
    final models = state.models;
    final textStyle =
        TextStyle(fontFamily: AppConstants.font, color: c.textPrimary);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;
    final double composerBottom =
        math.max(12.h + bottomSafe, 8.h + keyboardInset);
    final double composerTopPad = 4.h;

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                child: Obx(() {
                  final s = chat.session.value;
                  final messages = s?.messages ?? const <ReflectChatMessage>[];
                  final helplines = settings.helplines;
                  final playing = state._playingId.value;
                  final isEmpty = messages.isEmpty && !chat.isGenerating.value;
                  final showComposer = models.hasUsableModel ||
                      messages.isNotEmpty ||
                      chat.isGenerating.value;
                  final bottomClearance = showComposer
                      ? composerTopPad +
                          state._inputBoxHeight.value +
                          composerBottom
                      : bottomSafe + 16.h;

                  final visibleDim = constraints.maxHeight - bottomClearance;
                  final prev = state._lastViewportDim;
                  state._lastViewportDim = visibleDim;
                  if (state._stickToBottom && prev != null && visibleDim < prev) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!state.mounted || !state._scroll.hasClients) return;
                      if (state._stickToBottom) {
                        state._scroll
                            .jumpTo(state._scroll.position.maxScrollExtent);
                      }
                    });
                  }

                  if (isEmpty) {
                    state._stickToBottom = false;
                    if (state._showScrollToBottom.value) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (state.mounted && !state._scroll.hasClients) {
                          state._showScrollToBottom.value = false;
                        }
                      });
                    }
                    return Padding(
                      padding: EdgeInsets.only(bottom: keyboardInset),
                      child: _EmptyState(
                        temporary: chat.isTemporary.value,
                        needsModel: !models.hasUsableModel,
                        iconKey: state._centerTempIconKey,
                        tempJumpAnim: state._tempJumpAnim,
                        animatingTemp: state._tempJumping.value,
                        onOpenModels: () => unawaited(state._openModelsModal()),
                      ),
                    );
                  }

                  String? lastSupportId;
                  for (final m in messages.reversed) {
                    if (m.role == ReflectRole.support) {
                      lastSupportId = m.id;
                      break;
                    }
                  }
                  final streaming = chat.isGenerating.value;
                  final failure = chat.lastFailure.value;
                  final msgCount = messages.length;
                  final totalCount =
                      msgCount + (streaming ? 1 : 0) + (failure != null ? 1 : 0);

                  return NotificationListener<ScrollMetricsNotification>(
                    onNotification: (_) {
                      state._scheduleScrollSync();
                      return false;
                    },
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (n) {
                        if (n is UserScrollNotification &&
                            n.direction != ScrollDirection.idle) {
                          state._stickToBottom = false;
                        } else if (n is ScrollEndNotification &&
                            n.metrics.extentAfter <= 4.0) {
                          state._stickToBottom = true;
                        }
                        if (n is ScrollUpdateNotification ||
                            n is ScrollEndNotification) {
                          state._syncScrollToBottomButtonFromMetrics(n.metrics);
                        }
                        return false;
                      },
                      child: ListView.builder(
                        key: const ValueKey('reflect_chat_list'),
                        controller: state._scroll,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: EdgeInsets.fromLTRB(
                          16.w,
                          12.h,
                          16.w,
                          bottomClearance + 14.h,
                        ),
                        itemCount: totalCount,
                        itemBuilder: (context, index) {
                          if (index < msgCount) {
                            final m = messages[index];
                            if (m.role == ReflectRole.support) {
                              return helplines == null
                                  ? const SizedBox.shrink()
                                  : ReflectSupportCard(
                                      track: CrisisTrack.values[(m.crisisTrack ??
                                              1)
                                          .clamp(
                                              0, CrisisTrack.values.length - 1)],
                                      helplines: helplines,
                                      trustedContact:
                                          settings.trustedContact.value,
                                      onChangeCountry: state._changeCountry,
                                      onConfirmSafe: chat.crisisLocked &&
                                              m.id == lastSupportId
                                          ? chat.confirmSafe
                                          : null,
                                    );
                            }
                            return ReflectMessageBubble(
                              text: m.text,
                              fromUser: m.role == ReflectRole.user,
                              isPlaying: playing == m.id,
                              onPlay: m.role == ReflectRole.assistant
                                  ? () => state._play(m)
                                  : null,
                            );
                          }
                          if (streaming && index == msgCount) {
                            return _StreamingReplyBubble(
                              chat: chat,
                              thinkingStyle: textStyle.copyWith(
                                fontSize: 13.sp,
                                color: c.textSecondary,
                              ),
                            );
                          }
                          return _FailureNotice(
                            message: switch (failure!) {
                              ReflectFailure.loadFailed =>
                                ReflectStrings.modelLoadFailed,
                              ReflectFailure.timedOut =>
                                ReflectStrings.replyTimedOut,
                              ReflectFailure.generationFailed =>
                                ReflectStrings.replyFailed,
                            }.tr,
                            onRetry: chat.canRetry
                                ? () => unawaited(state._retry())
                                : null,
                          );
                        },
                      ),
                    ),
                  );
                }),
              );
            },
          ),
        ),
        Obx(() {
          final hasMessages =
              (chat.session.value?.messages ?? const <ReflectChatMessage>[])
                  .isNotEmpty;
          final showBottomSlot = models.hasUsableModel ||
              hasMessages ||
              chat.isGenerating.value ||
              models.loading.value;
          if (!showBottomSlot) return const SizedBox.shrink();
          final visibleFoot =
              (composerBottom - keyboardInset).clamp(0.0, double.infinity);
          final blurHeight = (state._inputBoxHeight.value +
                  composerTopPad +
                  visibleFoot +
                  48.h)
              .clamp(1.0, double.infinity);
          return Positioned(
            left: 0,
            right: 0,
            bottom: keyboardInset,
            height: blurHeight,
            child: IgnorePointer(
              child: ProgressiveEdgeBlur(
                edge: ProgressiveBlurEdge.bottom,
                sigma: 16,
                curve: Curves.easeInOut,
                fallbackColor: c.canvas.withValues(alpha: 0.78),
              ),
            ),
          );
        }),
        Obx(() {
          final visible = state._showScrollToBottom.value;
          final hasMessages =
              (chat.session.value?.messages ?? const <ReflectChatMessage>[])
                  .isNotEmpty;
          final isLoadingModel = models.loading.value;
          final showComposer = models.hasUsableModel ||
              hasMessages ||
              chat.isGenerating.value ||
              isLoadingModel;
          final bottomPos = showComposer
              ? composerTopPad +
                  state._inputBoxHeight.value +
                  composerBottom +
                  6.h
              : bottomSafe + 16.h;
          return Positioned(
            left: 0,
            right: 0,
            bottom: bottomPos,
            child: IgnorePointer(
              ignoring: !visible,
              child: Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.82, end: 1.0).animate(anim),
                      child: child,
                    ),
                  ),
                  child: visible
                      ? _ScrollToBottomButton(
                          key: const ValueKey('scroll_to_bottom_button'),
                          palette: c,
                          onTap: () => unawaited(state._animateToBottom()),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('scroll_to_bottom_hidden'),
                        ),
                ),
              ),
            ),
          );
        }),
        Obx(() {
          final hasMessages =
              (chat.session.value?.messages ?? const <ReflectChatMessage>[])
                  .isNotEmpty;
          final isLoadingModel = models.loading.value;
          final availableModels = models.availableModels;
          final selectedModelId = models.selectedId.value;
          final showBottomSlot = models.hasUsableModel ||
              hasMessages ||
              chat.isGenerating.value ||
              isLoadingModel;
          if (!showBottomSlot) return const SizedBox.shrink();
          return Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                12.w,
                composerTopPad,
                12.w,
                composerBottom,
              ),
              child: _MeasureHeight(
                onChange: (h) {
                  if (state.mounted &&
                      (h - state._inputBoxHeight.value).abs() > 0.5) {
                    state._inputBoxHeight.value = h;
                  }
                },
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: isLoadingModel
                      ? SizedBox(
                          key: const ValueKey('model_loading_dots'),
                          height: 50.h.clamp(46.0, 56.0),
                          child: Semantics(
                            label: ReflectStrings.modelLoading.tr,
                            child: Center(
                              child: _WaveformDots(
                                color: c.textSecondary,
                                dotSize: 7.w.clamp(6.0, 8.5),
                                gap: 5.w.clamp(4.0, 7.0),
                                amplitude: 3.4.h.clamp(2.4, 4.5),
                              ),
                            ),
                          ),
                        )
                      : ReflectInputBar(
                          key: const ValueKey('reflect_input_bar'),
                          generating: chat.isGenerating.value,
                          temporary: chat.isTemporary.value,
                          showVoiceMode: state.widget.enableVoiceMode,
                          modelLabel: models.selected?.displayName ??
                              ReflectStrings.openModelManager.tr,
                          availableModels: availableModels,
                          selectedModelId: selectedModelId,
                          onSelectModel: (e) => unawaited(models.select(e)),
                          onOpenModels: () => unawaited(state._openModelsModal()),
                          onSend: (t) => unawaited(state._send(t)),
                          onStop: () => unawaited(chat.stopGenerating()),
                          onVoiceMode: () => unawaited(state._startVoiceMode()),
                        ),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}

class _ScrollToBottomButton extends StatelessWidget {
  final ReflectPalette palette;
  final VoidCallback onTap;

  const _ScrollToBottomButton({
    super.key,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final double size = 44.w.clamp(40.0, 50.0);
    return Semantics(
      button: true,
      label: 'Scroll to bottom',
      child: Material(
        color: palette.raised,
        elevation: 4,
        shadowColor: palette.scrim,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: size,
            height: size,
            child: Center(
              child: Icon(
                Icons.arrow_downward_rounded,
                size: 22.sp.clamp(20.0, 25.0),
                color: palette.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MeasureHeight extends SingleChildRenderObjectWidget {
  final ValueChanged<double> onChange;
  const _MeasureHeight({required this.onChange, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasureHeight(onChange);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMeasureHeight renderObject,
  ) {
    renderObject.onChange = onChange;
  }
}

class _RenderMeasureHeight extends RenderProxyBox {
  _RenderMeasureHeight(this.onChange);
  ValueChanged<double> onChange;
  double? _lastHeight;

  @override
  void performLayout() {
    super.performLayout();
    final h = child?.size.height ?? 0;
    if (_lastHeight == null || (h - _lastHeight!).abs() > 0.5) {
      _lastHeight = h;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (attached) onChange(h);
      });
    }
  }
}

class _StreamingReplyBubble extends StatelessWidget {
  final OpenReflectController chat;
  final TextStyle thinkingStyle;

  const _StreamingReplyBubble({
    required this.chat,
    required this.thinkingStyle,
  });

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    final dir = Directionality.of(context);
    return Obx(() {
      final streaming = chat.streamingText.value;
      if (streaming.isEmpty) {
        final label = ReflectStrings.thinking.tr
            .replaceFirst(RegExp(r'(?:\.\.\.|…)+\s*$'), '');
        return Padding(
          padding: EdgeInsets.only(top: 4.h, bottom: 6.h),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: c.replyBubble,
                shape: SmoothRectangleBorder(
                  borderRadius: BorderRadiusDirectional.only(
                    topStart: Radius.circular(20.r),
                    topEnd: Radius.circular(20.r),
                    bottomEnd: Radius.circular(20.r),
                    bottomStart: Radius.circular(7.r),
                  ).resolve(dir),
                  smoothness: 0.8,
                ),
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 15.w, vertical: 11.h),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Flexible(child: Text(label, style: thinkingStyle)),
                    SizedBox(width: 7.w.clamp(5.0, 10.0)),
                    _WaveformDots(
                      color: thinkingStyle.color ?? c.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
      return ReflectMessageBubble(text: streaming, fromUser: false);
    });
  }
}

class _WaveformDots extends StatefulWidget {
  final Color color;
  final double? dotSize;
  final double? gap;
  final double? amplitude;

  const _WaveformDots({
    required this.color,
    this.dotSize,
    this.gap,
    this.amplitude,
  });

  @override
  State<_WaveformDots> createState() => _WaveformDotsState();
}

class _WaveformDotsState extends State<_WaveformDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1050),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double maxDot = widget.dotSize ?? 5.2.w.clamp(4.4, 6.4);
    final double gap = widget.gap ?? 3.2.w.clamp(2.5, 4.5);
    final double amp = widget.amplitude ?? 2.6.h.clamp(2.0, 3.6);
    final double height =
        math.max(14.h.clamp(12.0, 18.0), maxDot + amp * 2 + 2.0);

    return SizedBox(
      height: height,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) SizedBox(width: gap),
                Builder(
                  builder: (_) {
                    final phase =
                        (_controller.value * 2 * math.pi) - (i * 1.15);
                    final wave = math.sin(phase);
                    final norm = 0.5 + 0.5 * wave;
                    final dy = -wave * amp;
                    final dotSize = maxDot * (0.74 + 0.26 * norm);
                    final alpha = (0.45 + 0.55 * norm).clamp(0.0, 1.0);
                    return SizedBox(
                      width: maxDot,
                      height: height,
                      child: Center(
                        child: Transform.translate(
                          offset: Offset(0, dy),
                          child: Container(
                            width: dotSize,
                            height: dotSize,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: widget.color.withValues(alpha: alpha),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _FailureNotice extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const _FailureNotice({required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 8.h),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8.w,
        runSpacing: 4.h,
        children: [
          Text(
            message,
            style: TextStyle(
              fontFamily: AppConstants.font,
              fontSize: 13.sp,
              color: c.error,
            ),
          ),
          if (onRetry != null)
            TextButton.icon(
              onPressed: onRetry,
              icon: Icon(Icons.refresh_rounded, size: 18.sp, color: c.accent),
              label: Text(
                ReflectStrings.tryAgain.tr,
                style: TextStyle(
                  fontFamily: AppConstants.font,
                  fontSize: 13.sp,
                  color: c.accent,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final bool temporary;
  final bool needsModel;
  final GlobalKey iconKey;
  final Animation<double> tempJumpAnim;
  final bool animatingTemp;
  final VoidCallback onOpenModels;

  const _EmptyState({
    required this.temporary,
    required this.needsModel,
    required this.iconKey,
    required this.tempJumpAnim,
    required this.animatingTemp,
    required this.onOpenModels,
  });

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    final style = TextStyle(fontFamily: AppConstants.font, color: c.textPrimary);
    return Center(
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: 28.w, vertical: 20.h),
        child: AnimatedBuilder(
          animation: tempJumpAnim,
          builder: (context, _) {
            final raw = tempJumpAnim.value;
            final iconLanded = !temporary || !animatingTemp || raw >= 0.66;
            final textReveal = (!temporary || !animatingTemp)
                ? 1.0
                : const Interval(0.60, 1.0, curve: Curves.easeOutCubic)
                    .transform(raw);

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (temporary) ...[
                  Opacity(
                    opacity: iconLanded ? 1.0 : 0.0,
                    child: ChatDashedIcon(
                      key: iconKey,
                      color: c.textPrimary,
                      size: 52.w.clamp(44.0, 64.0),
                    ),
                  ),
                  SizedBox(height: 18.h),
                ],
                Opacity(
                  opacity: textReveal,
                  child: Transform.translate(
                    offset: Offset(0, (1.0 - textReveal) * 12.h),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          (needsModel
                                  ? ReflectStrings.noModelTitle
                                  : temporary
                                      ? ReflectStrings.temporaryChat
                                      : ReflectStrings.newChatGreeting)
                              .tr,
                          textAlign: TextAlign.center,
                          style: style.copyWith(
                            fontSize: 22.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: 8.h),
                        Text(
                          (needsModel
                                  ? ReflectStrings.noModelBody
                                  : temporary
                                      ? ReflectStrings.temporaryChatHint
                                      : ReflectStrings.privacyBody)
                              .tr,
                          textAlign: TextAlign.center,
                          style: style.copyWith(
                            fontSize: 14.sp,
                            color: c.textSecondary,
                            height: 1.45,
                          ),
                        ),
                        if (needsModel) ...[
                          SizedBox(height: 20.h),
                          Material(
                            color: c.surfaceActionBg,
                            shape: SmoothRectangleBorder(
                              borderRadius: BorderRadius.circular(24.r),
                              smoothness: 0.8,
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: onOpenModels,
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 20.w,
                                  vertical: 12.h,
                                ),
                                child: Text(
                                  ReflectStrings.openModelManager.tr,
                                  style: style.copyWith(
                                    fontSize: 14.5.sp,
                                    fontWeight: FontWeight.w600,
                                    color: c.surfaceActionFg,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _VoiceOverlay extends StatelessWidget {
  final VoiceModeController voice;
  final Color color;
  const _VoiceOverlay({required this.voice, required this.color});

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    return Material(
      color: c.background.withValues(alpha: 0.97),
      child: InkWell(
        onTap: () => unawaited(voice.stop()),
        child: SafeArea(
          child: Obx(() {
            final phase = voice.phase.value;
            final label = switch (phase) {
              VoicePhase.listening => ReflectStrings.listening,
              VoicePhase.thinking => ReflectStrings.thinking,
              VoicePhase.speaking => ReflectStrings.speaking,
              VoicePhase.idle => ReflectStrings.voiceMode,
            };
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ReflectBreathingOrb(
                  color: color,
                  size: 200.w,
                  intensity:
                      phase == VoicePhase.idle || phase == VoicePhase.thinking
                          ? 0
                          : 1,
                ),
                SizedBox(height: 28.h),
                Text(
                  label.tr,
                  style: TextStyle(
                    fontFamily: AppConstants.font,
                    fontSize: 18.sp,
                    color: c.textPrimary,
                  ),
                ),
                SizedBox(height: 12.h),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 32.w),
                  child: Text(
                    voice.heard.value,
                    textAlign: TextAlign.center,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppConstants.font,
                      fontSize: 15.sp,
                      color: c.textSecondary,
                    ),
                  ),
                ),
                SizedBox(height: 40.h),
                Text(
                  ReflectStrings.tapToEndVoice.tr,
                  style: TextStyle(
                    fontFamily: AppConstants.font,
                    fontSize: 13.sp,
                    color: c.textSecondary,
                  ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }
}
