// U-04 数值过渡
// 规格：|Δ| < 0.5 直接就位；城市切换整体淡入 150ms（不滚动数字）；其余 easeOutCubic(t/200ms)；
//       old == null 或系统 reduceMotion 时无动画；连续刷新以最新目标值重启动画，不排队。
import 'dart:ui' show lerpDouble;

import '../material.dart';
import '../../domain/format/t06_format.dart';

/// 数值变化的原因：刷新（滚动数字）或切换城市（整体淡入）。
enum ValueChangeMode { refresh, citySwitch }

/// U-04 的纯决策结果。
class NumberTransitionSpec {
  const NumberTransitionSpec({
    required this.animate,
    required this.fade,
    required this.duration,
    required this.curve,
  });

  /// 无动画（直接就位）。
  static const NumberTransitionSpec none = NumberTransitionSpec(
    animate: false,
    fade: false,
    duration: Duration.zero,
    curve: Curves.linear,
  );

  /// 城市切换：整体淡入，不做数字滚动。
  static const NumberTransitionSpec fadeSwitch = NumberTransitionSpec(
    animate: false,
    fade: true,
    duration: Duration(milliseconds: 150),
    curve: Curves.easeOut,
  );

  /// 普通刷新：数字 easeOutCubic 过渡 200ms。
  static const NumberTransitionSpec tween = NumberTransitionSpec(
    animate: true,
    fade: false,
    duration: Duration(milliseconds: 200),
    curve: Curves.easeOutCubic,
  );

  final bool animate;
  final bool fade;
  final Duration duration;
  final Curve curve;
}

/// U-04 纯决策：给定旧值/新值/变化原因，返回动画参数。
NumberTransitionSpec decideNumberTransition({
  double? oldValue,
  required double newValue,
  ValueChangeMode mode = ValueChangeMode.refresh,
  bool reduceMotion = false,
}) {
  if (reduceMotion || oldValue == null) {
    return NumberTransitionSpec.none;
  }
  if ((newValue - oldValue).abs() < 0.5) {
    return NumberTransitionSpec.none;
  }
  if (mode == ValueChangeMode.citySwitch) {
    return NumberTransitionSpec.fadeSwitch;
  }
  return NumberTransitionSpec.tween;
}

/// 从已格式化的文本里抽出「前缀 + 数字 + 后缀 + 小数位」。
///
/// ViewData 给的是格式化好的字符串（如 `21°C`、`体感 19°C`），
/// 过渡时只替换其中的数字部分，单位/文案保持原样。
class NumericLabel {
  const NumericLabel({
    required this.prefix,
    required this.value,
    required this.suffix,
    required this.decimals,
  });

  final String prefix;
  final double value;
  final String suffix;
  final int decimals;

  String render(double v) =>
      '$prefix${ValueFormatter.fixed(v, decimals)}$suffix';

  static NumericLabel? parse(String text) {
    final match = _numberPattern.firstMatch(text);
    if (match == null) return null;
    final raw = match.group(0);
    if (raw == null) return null;
    final value = double.tryParse(raw);
    if (value == null) return null;
    final dot = raw.indexOf('.');
    final decimals = dot < 0 ? 0 : raw.length - dot - 1;
    return NumericLabel(
      prefix: text.substring(0, match.start),
      value: value,
      suffix: text.substring(match.end),
      decimals: decimals,
    );
  }
}

final RegExp _numberPattern = RegExp(r'-?\d+(?:\.\d+)?');

/// U-04 的可复用 widget：文本变化时按规则做数字过渡或整体淡入。
class AnimatedNumberText extends StatefulWidget {
  const AnimatedNumberText({
    required this.text,
    super.key,
    this.style,
    this.mode = ValueChangeMode.refresh,
    this.reduceMotion = false,
    this.textAlign,
    this.maxLines = 1,
    this.overflow = TextOverflow.clip,
    this.semanticsLabel,
    this.textScaler,
  });

  /// 已格式化好的文本（可能包含数字）。
  final String text;
  final TextStyle? style;
  final ValueChangeMode mode;
  final bool reduceMotion;
  final TextAlign? textAlign;
  final int maxLines;
  final TextOverflow overflow;

  /// 读屏标签（E-05）；为空时用文本本身。
  final String? semanticsLabel;
  final TextScaler? textScaler;

  @override
  State<AnimatedNumberText> createState() => _AnimatedNumberTextState();
}

class _AnimatedNumberTextState extends State<AnimatedNumberText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late String _display;
  NumericLabel? _from;
  NumericLabel? _to;
  bool _useFade = false;

  @override
  void initState() {
    super.initState();
    _display = widget.text;
    _controller = AnimationController(vsync: this)..addListener(_onTick);
  }

  @override
  void didUpdateWidget(covariant AnimatedNumberText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text == widget.text) return;

    final oldLabel = NumericLabel.parse(oldWidget.text);
    final newLabel = NumericLabel.parse(widget.text);
    if (oldLabel == null || newLabel == null) {
      _controller.stop();
      setState(() {
        _useFade = false;
        _display = widget.text;
      });
      return;
    }

    final spec = decideNumberTransition(
      oldValue: oldLabel.value,
      newValue: newLabel.value,
      mode: widget.mode,
      reduceMotion: widget.reduceMotion,
    );
    _controller.stop();

    if (!spec.animate) {
      setState(() {
        _useFade = spec.fade;
        _display = widget.text;
      });
      return;
    }

    _from = oldLabel;
    _to = newLabel;
    _useFade = false;
    _controller.duration = spec.duration;
    _controller.value = 0;
    _controller.forward();
  }

  void _onTick() {
    final from = _from;
    final to = _to;
    if (from == null || to == null) return;
    final t = Curves.easeOutCubic.transform(_controller.value);
    final value = lerpDouble(from.value, to.value, t) ?? to.value;
    setState(() {
      _display = to.render(value);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Text(
      _display,
      style: widget.style,
      textAlign: widget.textAlign,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      textScaler: widget.textScaler,
    );
    final child = _useFade
        ? AnimatedSwitcher(
            duration: const Duration(milliseconds: 150),
            child: Text(
              _display,
              key: ValueKey<String>(_display),
              style: widget.style,
              textAlign: widget.textAlign,
              maxLines: widget.maxLines,
              overflow: widget.overflow,
              textScaler: widget.textScaler,
            ),
          )
        : text;
    return Semantics(
      label: widget.semanticsLabel ?? widget.text,
      excludeSemantics: true,
      child: child,
    );
  }
}
