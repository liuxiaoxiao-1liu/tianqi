# 隐私政策公开页（P0-3）

商店审核表里的「隐私政策网址」填的就是这个页面。

## 不要手改 index.html

`index.html` 由应用内的正文生成，是同一份文案的两个出口：

```
lib/ui/privacy_policy.dart  ── dart run tool/gen_privacy_site.dart ──>  tool/privacy_site/index.html
```

改文案 = 改 `lib/ui/privacy_policy.dart`，然后重新生成一次（`scripts/check_docs.sh`
会校验两者是否一致，改了忘了生成会直接报错）。

## 部署（Cloudflare Pages，一条命令）

```bash
npx wrangler pages deploy tool/privacy_site --project-name qinglan-privacy
```

- 第一次运行会让你 `wrangler login`（浏览器里点一下授权），之后不用再登录。
- 部署成功会打印一个地址，形如 `https://qinglan-privacy.pages.dev`。
- 把这个地址填进各商店后台的「隐私政策网址」；以后改了文案重跑同一条命令即可。

### 备选：GitHub Pages

不想用 Cloudflare 的话，把 `index.html` 推到任意**公开**仓库的根目录（或 `docs/`），
在仓库 Settings → Pages 里把 Source 指向该分支，地址形如
`https://<用户名>.github.io/<仓库名>/`。

## 页面上还缺一样东西

`tool/gen_privacy_site.dart` 顶部的 `kContactEmail` 目前是空的，页面会回退成
「应用商店页公示的开发者联系方式」。想让审核和用户都能直接联系到你，
把邮箱填进去再跑一遍生成命令即可。

## 本地预览

```bash
python3 -m http.server 8811 --directory tool/privacy_site
# 打开 http://127.0.0.1:8811/
```
