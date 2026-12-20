import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Material Symbols `chat_dashed` outlined icon rendered via SVG so it matches
/// standard Material Icons sizing and tinting without bundling an extra font.
class ChatDashedIcon extends StatelessWidget {
  final double size;
  final Color color;

  const ChatDashedIcon({
    super.key,
    this.size = 24,
    required this.color,
  });

  static const String _svg =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 -960 960 960">'
      '<path d="M80-480v-160h80v160H80Zm0 400v-320h80v125l46-45h114v80h-80L80-80Zm320-160v-80h160v80H400Zm240 0v-80h160v-80h80v80q0 33-23.5 56.5T800-240H640Zm160-240v-160h80v160h-80Zm0-239v-81H640v-80h160q33 0 56.5 23.5T880-800v81h-80Zm-400-81v-80h160v80H400ZM80-719v-81q0-33 23.5-56.5T160-880h160v80H160v81H80Z"/>'
      '</svg>';

  @override
  Widget build(BuildContext context) {
    return SvgPicture.string(
      _svg,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }
}
