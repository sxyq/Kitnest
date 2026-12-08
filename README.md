# Kitnest 旧审阅资料归档

此分支保存 Full 与 Lite 各 29 份旧审阅文档、3 张旧审阅表、旧台账工具及 Lite 已退役的 4 个旧审计脚本。路径前缀分别为 `full/` 和 `lite/`；其后保持原仓库相对路径。

## 恢复

```sh
git clone --single-branch --branch archive/pre-deep-review-audit https://github.com/sxyq/Kitnest.git kitnest-review-archive
git -C kitnest-review-archive archive --format=tar archive/pre-deep-review-audit full lite | tar -xf - -C .
```

归档历史沿用 Git 分支；恢复指定文件时，从相应的 `full/<原路径>` 或 `lite/<原路径>` 取回。
