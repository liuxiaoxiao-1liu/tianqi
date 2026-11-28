# design/ —— 设计素材

| 目录 | 内容 | 是否入库 |
|---|---|---|
| `source/scenes/` | 场景母版（1440×3120 WebP，12 张）：晴/多云/雨/雪/雾/雷 × 昼夜（12 格全真图） | ✅ |
| `source/overlays/` | 叠加层母版（1080×2340 WebP，4 张）：雨/雪/雾/闪电 | ✅ |
| `raw-export/` | AI 生成的原始导出（1440×2560 PNG，4 张，**带「AI生成」水印**） | ❌（`.gitignore`） |

## 为什么母版和成品不一样大

`assets/` 里的成品由 `tool/build_assets.py pack` 从母版生成：场景缩到 **1280 宽 / q85**，
叠加层保留 1080 宽 / q88。依据是整图只在 1272dp 宽的屏幕上按 `cover × 1.06` 绘制——
存 1440 宽的部分永远显示不出来，却要多占约 1.9MB 包体（E-01 预算 25MB/ABI）。

按显示宽度 1:1 对比母版，重打包的 PSNR 为 40.6–44.5dB（肉眼无差），叠加层是低频噪声，缩放无感。

## 改素材的正确顺序

```bash
# 1) 换母版（保持 1440×3120 / 1080×2340 的构图与命名）
cp 新图.webp design/source/scenes/03_cloudy.webp

# 2) 重打包 + 重新采样配色（缺一不可：配色表决定前景用白字还是深墨）
python3 tool/build_assets.py pack
python3 tool/build_assets.py palette

# 3) 一致性 + 门禁
python3 tool/build_assets.py verify
scripts/check.sh
```

配色表 (`lib/ui/scene/scene_palette.g.dart`) 是生成文件，**不要手改**；
`flutter test` 有三条用例会核对「素材存在 / 尺寸比例 / 顶部文字区平均色 ±6/255」，漏跑 `palette` 会直接红。
