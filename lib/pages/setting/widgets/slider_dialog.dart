import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:material_ui/material_ui.dart';

class SliderDialog extends StatefulWidget {
  const SliderDialog({
    super.key,
    required this.value,
    required this.title,
    required this.min,
    required this.max,
    this.divisions,
    this.suffix = '',
    this.precise = 1,
  });

  final double value;
  final Widget title;
  final double min;
  final double max;
  final int? divisions;
  final String suffix;
  final int precise;

  @override
  State<SliderDialog> createState() => _SliderDialogState();
}

class _SliderDialogState extends State<SliderDialog> {
  late double _tempValue;

  @override
  void initState() {
    super.initState();
    _tempValue = widget.value;
  }

  double get _step {
    if (widget.divisions != null && widget.divisions! > 0) {
      return (widget.max - widget.min) / widget.divisions!;
    }
    return widget.precise == 0 ? 1.0 : 0.1;
  }

  void _nudge(int dir) {
    final next = (_tempValue + _step * dir)
        .clamp(widget.min, widget.max)
        .toPrecision(widget.precise);
    setState(() => _tempValue = next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppDesign.of(context);
    final formatted =
        '${_tempValue.toStringAsFixed(widget.precise)}${widget.suffix}';
    return DesignAlertDialog(
      title: widget.title,
      contentPadding: const .only(top: 12, left: 14, right: 14, bottom: 10),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                DesignIconTile(
                  tooltip: '减小',
                  onTap: _tempValue > widget.min ? () => _nudge(-1) : null,
                  icon: DesignThemeIcon(
                    role: AppIconRole.minus,
                    size: 20,
                    color: _tempValue > widget.min
                        ? cs.primary
                        : cs.outline.withValues(alpha: 0.45),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.isFluent
                        ? tokens.elevatedFillColor
                        : cs.primaryContainer,
                    borderRadius: BorderRadius.circular(tokens.controlRadius),
                    border: tokens.isFluent
                        ? Border.all(color: tokens.hairlineColor)
                        : null,
                  ),
                  child: Text(
                    formatted,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: tokens.isFluent
                          ? cs.onSurface
                          : cs.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                DesignIconTile(
                  tooltip: '增大',
                  onTap: _tempValue < widget.max ? () => _nudge(1) : null,
                  icon: DesignThemeIcon(
                    role: AppIconRole.add,
                    size: 20,
                    color: _tempValue < widget.max
                        ? cs.primary
                        : cs.outline.withValues(alpha: 0.45),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Slider(
              value: _tempValue.clamp(widget.min, widget.max),
              min: widget.min,
              max: widget.max,
              divisions: widget.divisions,
              label: formatted,
              onChanged: (double value) {
                setState(() {
                  _tempValue = value.toPrecision(widget.precise);
                });
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: Navigator.of(context).pop,
          child: Text(
            '取消',
            style: TextStyle(color: cs.outline),
          ),
        ),
        FilledButton.tonal(
          onPressed: () => Navigator.pop(context, _tempValue),
          child: const Text('确定'),
        ),
      ],
    );
  }
}
