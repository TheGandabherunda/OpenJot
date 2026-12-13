import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';

import '../../core/constants.dart';
import '../../core/models/reflect_chat.dart';
import '../../core/open_reflect_strings.dart';
import '../../core/services/hive_service.dart';
import '../../core/services/open_reflect/crisis_pre_check.dart';
import '../../core/services/open_reflect/helpline_directory.dart';
import '../../core/services/open_reflect/inference_guard.dart';
import '../../core/services/open_reflect/speech_service.dart';
import '../../core/services/open_reflect/tts_service.dart';
import '../../core/theme.dart';
import '../../core/widgets/app_alert_dialog.dart';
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
import 'widgets/reflect_breathing_orb.dart';
import 'widgets/reflect_input_bar.dart';
import 'widgets/reflect_message_bubble.dart';
import 'widgets/reflect_support_card.dart';
import 'widgets/reflect_palette.dart';

/// Opens OpenReflect from the Home "+" long-press: ~90% height, scroll
/// controlled, with a gentle spring-like curve.
Future<void> showOpenReflectSheet(BuildContext context) async {
  OpenReflectBinding.ensure();
  Get.find<OpenReflectController>().startNewChat();
  final c = ReflectPalette.of(context);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: c.background,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28.r)),
    ),
    clipBehavior: Clip.antiAlias,
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
      reverseDuration: Duration(milliseconds: 260),
      reverseCurve: Curves.easeInCubic,
    ),
    builder: (_) => const FractionallySizedBox(
      heightFactor: 0.9,
      child: OpenReflectSheet(),
    ),
  );
  if (Get.isRegistered<OpenReflectController>()) {
    Get.find<OpenReflectController>().onSheetClosed();
  }
  if (Get.isRegistered<VoiceModeController>()) {
    await Get.find<VoiceModeController>().stop();
  }
  if (Get.isRegistered<TtsService>()) await Get.find<TtsService>().stop();
  OpenReflectBinding.release();
}

class OpenReflectSheet extends StatefulWidget {
  const OpenReflectSheet({super.key});

  @override
  State<OpenReflectSheet> createState() => _OpenReflectSheetState();
}

class _OpenReflectSheetState extends State<OpenReflectSheet> {
  final OpenReflectController chat = Get.find<OpenReflectController>();
  final ChatHistoryController history = Get.find<ChatHistoryController>();
  final ModelManagerController models = Get.find<ModelManagerController>();
  final ReflectSettingsController settings = Get.find<ReflectSettingsController>();
  final VoiceModeController voice = Get.find<VoiceModeController>();
  final SpeechService speech = Get.find<SpeechService>();
  final TtsService tts = Get.find<TtsService>();
  final HiveService hive = Get.find<HiveService>();
  final ScrollController _scroll = ScrollController();

  final RxBool _dictating = false.obs;
  final RxnString _dictation = RxnString();
  final RxnString _playingId = RxnString();
  Worker? _autoScroll;
  Worker? _autoSpeakWorker;
  int _lastMessageCount = 0;

  @override
  void initState() {
    super.initState();
    _autoScroll = ever<Object?>(chat.streamingText, (_) => _scrollToEnd());
    _autoSpeakWorker = ever<ReflectChatSession?>(chat.session, _maybeAutoSpeak);
    tts.onMissingVoice = (lang) {
      if (lang.startsWith('kn')) CustomToast.showToast(ReflectStrings.kannadaVoiceMissing.tr);
    };
  }

  @override
  void dispose() {
    _autoScroll?.dispose();
    _autoSpeakWorker?.dispose();
    _scroll.dispose();
    tts.onMissingVoice = null;
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _maybeAutoSpeak(ReflectChatSession? s) {
    final count = s?.messages.length ?? 0;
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

  Future<bool> _ensureSpeechNotice() async {
    if (hive.openReflectSttNoticeAcknowledged) return true;
    final ok = await showAppAlertDialog<bool>(
      context: context,
      title: ReflectStrings.speechNoticeTitle.tr,
      message: ReflectStrings.speechNoticeBody.tr,
      actionsBuilder: (d) => <AppAlertAction>[
        AppAlertAction(label: AppConstants.cancel.tr, onPressed: () => Navigator.of(d).pop(false)),
        AppAlertAction(label: AppConstants.done.tr, isDefault: true, onPressed: () => Navigator.of(d).pop(true)),
      ],
    );
    if (ok == true) await hive.setOpenReflectSttNoticeAcknowledged(true);
    return ok == true;
  }

  Future<bool> _ensureModel() async {
    if (!models.hasUsableModel) {
      chat.page.value = ReflectPage.models;
      CustomToast.showToast(ReflectStrings.noModelTitle.tr);
      return false;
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

  Future<void> _toggleDictation() async {
    if (_dictating.value) {
      await speech.stop();
      _dictating.value = false;
      return;
    }
    if (!await _ensureSpeechNotice()) return;
    _dictating.value = true;
    _dictation.value = '';
    final result = await speech.listen(
      localeId: await speech.resolveLocale(settings.speechLocale),
      onWords: (w) => _dictation.value = w,
      onFinal: (_) => _dictating.value = false,
    );
    if (result != SpeechStartResult.started) {
      _dictating.value = false;
      CustomToast.showToast(
        (result == SpeechStartResult.permissionDenied
                ? ReflectStrings.micPermissionNeeded
                : ReflectStrings.speechUnavailable)
            .tr,
      );
    }
  }

  Future<void> _startVoiceMode() async {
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

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    return Obx(() {
      final page = chat.page.value;
      final drawerOpen = chat.drawerOpen.value;
      return Stack(
        children: [
          Column(
            children: [
              _Header(
                chat: chat,
                settings: settings,
                onBack: page == ReflectPage.chat
                    ? null
                    : () => chat.page.value =
                        page == ReflectPage.models ? ReflectPage.settings : ReflectPage.chat,
              ),
              Expanded(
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
                        onOpenModels: () => chat.page.value = ReflectPage.models,
                      ),
                    ReflectPage.models => ReflectModelManagerView(
                        key: const ValueKey('models'),
                        models: models,
                      ),
                  },
                ),
              ),
            ],
          ),
          // In-sheet history drawer, sliding from the leading edge.
          IgnorePointer(
            ignoring: !drawerOpen,
            child: AnimatedOpacity(
              opacity: drawerOpen ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: GestureDetector(
                onTap: () => chat.drawerOpen.value = false,
                child: ColoredBox(
                  color: c.scrim,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
          // Sized to the sheet, not the screen: on tablets and in landscape
          // the sheet is narrower than the display.
          LayoutBuilder(
            builder: (context, box) {
              final width = (box.maxWidth * 0.82).clamp(0.0, 360.0);
              return Stack(
                children: [
                  AnimatedPositionedDirectional(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    top: 0,
                    bottom: 0,
                    start: drawerOpen ? 0 : -width,
                    width: width,
                    child: ReflectHistoryDrawer(
                      history: history,
                      activeChatId: chat.session.value?.id,
                      onOpen: chat.openChat,
                      onSettings: () {
                        chat.drawerOpen.value = false;
                        chat.page.value = ReflectPage.settings;
                      },
                    ),
                  ),
                ],
              );
            },
          ),
          if (voice.active.value)
            Positioned.fill(child: _VoiceOverlay(voice: voice, color: c.accent)),
        ],
      );
    });
  }
}

class _Header extends StatelessWidget {
  final OpenReflectController chat;
  final ReflectSettingsController settings;
  final VoidCallback? onBack;

  const _Header({required this.chat, required this.settings, this.onBack});

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    final box = BoxConstraints(minWidth: 44.w, minHeight: 44.w);
    return Obx(() {
      final temp = chat.isTemporary.value;
      final page = chat.page.value;
      final title = switch (page) {
        ReflectPage.chat => ReflectStrings.openReflect,
        ReflectPage.settings => ReflectStrings.reflectSettings.tr,
        ReflectPage.models => ReflectStrings.modelsAndVoices.tr,
      };
      return Container(
        color: temp ? c.raised : null,
        padding: EdgeInsets.fromLTRB(6.w, 8.h, 6.w, 4.h),
        child: Column(
          children: [
            Container(
              width: 36.w,
              height: 4.h,
              margin: EdgeInsets.only(bottom: 6.h),
              decoration: BoxDecoration(color: c.divider, borderRadius: BorderRadius.circular(2.r)),
            ),
            Row(
              children: [
                if (onBack != null)
                  IconButton(
                    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                    constraints: box,
                    onPressed: onBack,
                    icon: Icon(Icons.arrow_back_rounded, color: c.textPrimary),
                  )
                else
                  IconButton(
                    tooltip: ReflectStrings.chatHistory.tr,
                    constraints: box,
                    onPressed: () => chat.drawerOpen.toggle(),
                    icon: Icon(Icons.menu_rounded, color: c.textPrimary),
                  ),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppConstants.font,
                          fontSize: 17.sp,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                      if (page == ReflectPage.chat && temp)
                        Text(
                          ReflectStrings.temporaryChatBadge.tr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontFamily: AppConstants.font, fontSize: 12.sp, color: c.textSecondary),
                        ),
                    ],
                  ),
                ),
                if (page == ReflectPage.chat) ...[
                  if (chat.hadCrisis && !chat.crisisLocked)
                    IconButton(
                      tooltip: ReflectStrings.getSupport.tr,
                      constraints: box,
                      onPressed: () => unawaited(chat.showSupportAgain()),
                      icon: Icon(Icons.favorite_rounded, color: c.accent),
                    ),
                  IconButton(
                    tooltip: ReflectStrings.autoSpeak.tr,
                    constraints: box,
                    onPressed: () => settings.setAutoSpeak(!settings.autoSpeak.value),
                    icon: Icon(
                      settings.autoSpeak.value ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                      color: settings.autoSpeak.value ? c.accent : c.textSecondary,
                    ),
                  ),
                  IconButton(
                    tooltip: ReflectStrings.temporaryChat.tr,
                    constraints: box,
                    onPressed: chat.toggleTemporary,
                    icon: Icon(
                      temp ? Icons.timer_rounded : Icons.timer_outlined,
                      color: temp ? c.accent : c.textSecondary,
                    ),
                  ),
                  IconButton(
                    tooltip: ReflectStrings.newChat.tr,
                    constraints: box,
                    onPressed: () => chat.startNewChat(temporary: false),
                    icon: Icon(Icons.add_rounded, color: c.textPrimary),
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

class _ChatBody extends StatelessWidget {
  final _OpenReflectSheetState state;
  const _ChatBody({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    final chat = state.chat;
    final settings = state.settings;
    final models = state.models;
    final textStyle = TextStyle(fontFamily: AppConstants.font, color: c.textPrimary);

    return Column(
      children: [
        Expanded(
          child: Obx(() {
            final s = chat.session.value;
            final messages = s?.messages ?? const <ReflectChatMessage>[];
            final streaming = chat.streamingText.value;
            final helplines = settings.helplines;
            final playing = state._playingId.value;

            if (messages.isEmpty && streaming.isEmpty) {
              return _EmptyState(
                temporary: chat.isTemporary.value,
                needsModel: !models.hasUsableModel,
                onOpenModels: () => chat.page.value = ReflectPage.models,
              );
            }

            String? lastSupportId;
            for (final m in messages.reversed) {
              if (m.role == ReflectRole.support) {
                lastSupportId = m.id;
                break;
              }
            }
            return ListView(
              controller: state._scroll,
              padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 16.h),
              children: [
                for (final m in messages)
                  if (m.role == ReflectRole.support)
                    helplines == null
                        ? const SizedBox.shrink()
                        : ReflectSupportCard(
                            track: CrisisTrack.values[(m.crisisTrack ?? 1).clamp(0, CrisisTrack.values.length - 1)],
                            helplines: helplines,
                            trustedContact: settings.trustedContact.value,
                            onChangeCountry: state._changeCountry,
                            onConfirmSafe:
                                chat.crisisLocked && m.id == lastSupportId ? chat.confirmSafe : null,
                          )
                  else
                    ReflectMessageBubble(
                      text: m.text,
                      fromUser: m.role == ReflectRole.user,
                      isPlaying: playing == m.id,
                      onPlay: m.role == ReflectRole.assistant ? () => state._play(m) : null,
                    ),
                if (chat.isGenerating.value)
                  streaming.isEmpty
                      ? Padding(
                          padding: EdgeInsets.symmetric(vertical: 8.h),
                          child: Text(ReflectStrings.thinking.tr,
                              style: textStyle.copyWith(fontSize: 13.sp, color: c.textSecondary)),
                        )
                      : ReflectMessageBubble(text: streaming, fromUser: false),
                if (chat.lastFailure.value case final failure?)
                  _FailureNotice(
                    message: switch (failure) {
                      ReflectFailure.loadFailed => ReflectStrings.modelLoadFailed,
                      ReflectFailure.timedOut => ReflectStrings.replyTimedOut,
                      ReflectFailure.generationFailed => ReflectStrings.replyFailed,
                    }.tr,
                    onRetry: chat.canRetry ? () => unawaited(state._retry()) : null,
                  ),
              ],
            );
          }),
        ),
        Obx(() => models.loading.value
            ? Padding(
                padding: EdgeInsets.only(bottom: 6.h),
                child: Text(ReflectStrings.modelLoading.tr,
                    style: textStyle.copyWith(fontSize: 12.5.sp, color: c.textSecondary)),
              )
            : const SizedBox.shrink()),
        Padding(
          padding: EdgeInsets.fromLTRB(12.w, 4.h, 12.w, 8.h + MediaQuery.viewInsetsOf(context).bottom),
          child: Obx(() => ReflectInputBar(
                generating: chat.isGenerating.value,
                listening: state._dictating.value,
                dictation: state._dictation.value,
                onSend: (t) => unawaited(state._send(t)),
                onStop: () => unawaited(chat.stopGenerating()),
                onMic: () => unawaited(state._toggleDictation()),
                onVoiceMode: () => unawaited(state._startVoiceMode()),
              )),
        ),
        Padding(
          padding: EdgeInsets.only(bottom: 8.h, left: 24.w, right: 24.w),
          child: Text(
            ReflectStrings.aiDisclosure.tr,
            textAlign: TextAlign.center,
            style: textStyle.copyWith(fontSize: 11.5.sp, color: c.textSecondary),
          ),
        ),
      ],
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
            style: TextStyle(fontFamily: AppConstants.font, fontSize: 13.sp, color: c.error),
          ),
          if (onRetry != null)
            TextButton.icon(
              onPressed: onRetry,
              icon: Icon(Icons.refresh_rounded, size: 18.sp, color: c.accent),
              label: Text(
                ReflectStrings.tryAgain.tr,
                style: TextStyle(fontFamily: AppConstants.font, fontSize: 13.sp, color: c.accent),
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
  final VoidCallback onOpenModels;

  const _EmptyState({required this.temporary, required this.needsModel, required this.onOpenModels});

  @override
  Widget build(BuildContext context) {
    final c = ReflectPalette.of(context);
    final style = TextStyle(fontFamily: AppConstants.font, color: c.textPrimary);
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(28.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ReflectBreathingOrb(color: c.accent, size: 96.w),
            SizedBox(height: 20.h),
            Text(
              (needsModel ? ReflectStrings.noModelTitle : ReflectStrings.newChatGreeting).tr,
              textAlign: TextAlign.center,
              style: style.copyWith(fontSize: 20.sp, fontWeight: FontWeight.w600),
            ),
            SizedBox(height: 8.h),
            Text(
              (needsModel
                      ? ReflectStrings.noModelBody
                      : temporary
                          ? ReflectStrings.temporaryChatHint
                          : ReflectStrings.newChatHint)
                  .tr,
              textAlign: TextAlign.center,
              style: style.copyWith(fontSize: 14.sp, color: c.textSecondary, height: 1.4),
            ),
            if (needsModel) ...[
              SizedBox(height: 16.h),
              FilledButton(
                onPressed: onOpenModels,
                style: FilledButton.styleFrom(
                  backgroundColor: c.accent,
                  foregroundColor: c.onAccent,
                  minimumSize: Size(160.w, 48.h),
                ),
                child: Text(ReflectStrings.openModelManager.tr),
              ),
            ],
          ],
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
                  intensity: phase == VoicePhase.idle || phase == VoicePhase.thinking ? 0 : 1,
                ),
                SizedBox(height: 28.h),
                Text(label.tr,
                    style: TextStyle(fontFamily: AppConstants.font, fontSize: 18.sp, color: c.textPrimary)),
                SizedBox(height: 12.h),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 32.w),
                  child: Text(
                    voice.heard.value,
                    textAlign: TextAlign.center,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontFamily: AppConstants.font, fontSize: 15.sp, color: c.textSecondary),
                  ),
                ),
                SizedBox(height: 40.h),
                Text(ReflectStrings.tapToEndVoice.tr,
                    style: TextStyle(fontFamily: AppConstants.font, fontSize: 13.sp, color: c.textSecondary)),
              ],
            );
          }),
        ),
      ),
    );
  }
}
