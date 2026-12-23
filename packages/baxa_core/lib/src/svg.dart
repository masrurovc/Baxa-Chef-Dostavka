import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// Ilovaning o'z SVG ikonlari. Emoji va matn belgilari ishlatilmaydi: ular har telefonda har xil chiqadi.
const _shapes = {
  'star': '<path fill="#000" d="M12 2.6c.5 0 .9.3 1.1.7l2.3 4.8 5.2.7c1 .1 1.4 1.4.7 2.1l-3.8 3.7.9 5.2c.2 1-.9 1.8-1.8 1.3L12 18.6l-4.6 2.5c-.9.5-2-.3-1.8-1.3l.9-5.2-3.8-3.7c-.7-.7-.3-2 .7-2.1l5.2-.7 2.3-4.8c.2-.4.6-.7 1.1-.7z"/>',
  'warning': '<path fill="none" stroke="#000" stroke-width="2" stroke-linejoin="round" d="M10.4 4.3 2.7 17.6A1.9 1.9 0 0 0 4.3 20.400h15.400a1.900 1.900 0 0 0 1.600-2.800L13.600 4.300a1.900 1.900 0 0 0-3.200 0z"/><path fill="none" stroke="#000" stroke-width="2.200" stroke-linecap="round" d="M12 9.500v4M12 16.800v.100"/>',
  'check': '<path fill="none" stroke="#000" stroke-width="2.800" stroke-linecap="round" stroke-linejoin="round" d="m5 12.800 4.600 4.500L19.200 7"/>',
  'card': '<rect x="2.500" y="5" width="19" height="14" rx="3.200" fill="none" stroke="#000" stroke-width="1.900"/><path fill="#000" d="M2.500 8.600h19v3h-19z"/><path fill="none" stroke="#000" stroke-width="1.900" stroke-linecap="round" d="M6.500 15.400h4"/>',
  'cash': '<rect x="2.500" y="6" width="19" height="12" rx="2.600" fill="none" stroke="#000" stroke-width="1.900"/><circle cx="12" cy="12" r="2.700" fill="none" stroke="#000" stroke-width="1.900"/><path fill="none" stroke="#000" stroke-width="2" stroke-linecap="round" d="M6 12h.100M17.900 12h.100"/>',
  'wallet': '<path fill="none" stroke="#000" stroke-width="1.900" stroke-linejoin="round" d="M4.500 7.500h13.300a2.700 2.700 0 0 1 2.700 2.700v6.600a2.700 2.700 0 0 1-2.700 2.700H6.200a2.700 2.700 0 0 1-2.700-2.700V6.700A2.200 2.200 0 0 1 5.700 4.500h10.800"/><circle cx="16.200" cy="13.500" r="1.500" fill="#000"/>',
  'log': '<path fill="none" stroke="#000" stroke-width="1.900" stroke-linecap="round" stroke-linejoin="round" d="M4 18.500 8.500 12l4 3.500L20 5.500"/><path fill="none" stroke="#000" stroke-width="1.900" stroke-linecap="round" d="M15.500 5.500H20V10"/>',
};

class SvgIcon extends StatelessWidget {
  const SvgIcon(this.name, {super.key, this.size = 22, this.color});
  final String name;
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) => SvgPicture.string(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">${_shapes[name]}</svg>', width: size, height: size,
        colorFilter: ColorFilter.mode(color ?? IconTheme.of(context).color ?? Colors.black, BlendMode.srcIn),
      );
}
