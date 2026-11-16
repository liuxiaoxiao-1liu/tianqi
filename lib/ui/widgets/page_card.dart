// 浅色内容页的统一卡片：白色玻璃 + 细描边 + 20 圆角。
// 设置/关于/搜索/城市共用，避免每个页面各自用 Material 默认表面。
import '../material.dart';
import '../theme/tokens.dart';

class PageCard extends StatelessWidget {
  const PageCard({
    required this.child,
    super.key,
    this.padding = const EdgeInsets.all(UiSpacing.lg),
    this.margin,
    this.color = kPageCardColor,
    this.borderColor = kPageCardBorder,
    this.radius = UiRadius.lg,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final Color color;
  final Color borderColor;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        border: Border.all(color: borderColor),
        boxShadow: kPageCardShadow,
      ),
      child: Material(
        color: color,
        borderRadius: borderRadius,
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
