---
name: docx-render
description: 只读地"看到" .docx 文档——用 Windows 宿主机上真实的 Word 引擎导出 PDF，再逐页栅格化成 PNG，并抽出纯文本，使 Agent 能检查文档的真实排版（分页、断行、表格、字体），而不只是读 XML。当需要验证一份 docx 的展示效果、核对修改后的排版、或从 Word 文档里提取内容时使用。绝不修改原文件。
whenToUse: 用户问"改完的 Word 长什么样"、"这份 docx 排版对不对"、"帮我看看 Word 文档内容"，或需要渲染 .docx 的版面/分页时加载。
---

# docx-render — 只读地"看到" Word 文档

```
.dsh/skills/docx-render/scripts/render_docx.sh "docs/某文档.docx"
```

产物（路径打在输出 `---` 之后）：

| 产物 | 用途 |
|---|---|
| `text.md` | 全文纯文本（Word 的 `Content.Text`，UTF-8、LF），给 `read` 建立全局理解 |
| `png/page-NNN.png` | 每页一张真·Word 渲染，给 `read_image` 看版式 |
| `doc.pdf` | 中间产物，需要原样交付时直接给用户 |

实测：2 页中文文档 **2.2 秒**（Word 冷启动也只要一次）。

## 关键坑：绝不用 PowerShell 调 Word 的保存

这是本技能存在的**唯一理由**。同一台机器上：

| 驱动方式 | `Documents.Open` / `ComputeStatistics` | `SaveAs2` / `ExportAsFixedFormat` |
|---|---|---|
| PowerShell `New-Object -ComObject Word.Application` | ✅ 正常 | ❌ **死锁**：CPU 单核占用上涨、I/O 恒为 0、无对话框、主窗口 `Responding=True`，永不返回 |
| `cscript` 跑 VBScript | ✅ | ✅ **1.4 秒完成** |

排查时已排除：PDF 打印机缺失、`Visible=$true`、加载项（OfficePLUS/OneNote）、TEMP 或用户目录不可写、`BackgroundSave`、`AddToRecentFiles`、/safe 模式、用户交互式会话、文档本身（Word 自己 `Documents.Add()` 的新文档同样死锁）。换 `SaveAs2`/`ExportAsFixedFormat` 接口、换 txt/rtf/docx/pdf 目标格式，全都一样。

**结论：Word 的保存管线在 PowerShell 的 late-bound COM 适配器下死锁，在 cscript 下完全正常。** 因此 `render_docx.ps1` 只做拷贝和起进程，**一行 COM 都不碰**；所有 Word 调用都在 `render_docx.vbs` 里。

## 实现要点

1. **路径经环境变量传给 VBScript**（`DOCX_SRC`/`DOCX_PDF`/`DOCX_TXT`），脚本本身保持纯 ASCII——中文路径嵌进 `.vbs` 会被代码页毁掉。
2. **每次运行前清空 scratch root**：`%TEMP%\docx-render\<slug>` 整个删掉，slug 是源文件 Windows 路径的 sha1 前 10 位；WSL 侧产物落在 `.dsh.local/docx-render/<slug>/`（已 gitignore）。
3. **只开私有副本**：源文件被 `Copy-Item` 到 Windows 临时目录，以 `ReadOnly` 打开，原文件永不参与。
4. **Word 实例自己起、自己关**：VBS 里 `CreateObject` 得到的实例由脚本 `Quit()`；若运行前 `WINWORD_WAS_RUNNING>0`，说明用户本来开着 Word，输出会标出来。
5. **文本是 UTF-16LE**：FSO 写不了 UTF-8，所以 `.vbs` 写 UTF-16，`render_docx.sh` 用 `iconv -f UTF-16 -t UTF-8` 转码并 `sed` 去掉 CR。
6. **栅格化不依赖 Pillow/numpy**：`rasterize_pdf.py` 用 pypdfium2（装在 `.dsh.local/py312`，`uv pip install --python $(command -v python3) --target`）+ 手写 PNG 编码器（zlib + CRC32），通道顺序按 pdfium 报的 `mode` 做切片重排。
7. **`cscript //T:180` 兜底**：Word 若真的卡住，脚本自带超时，不会无声挂死整轮运行。

## 参数

| 参数 | 作用 |
|---|---|
| `--dpi N` | 渲染 DPI，默认 110 |
| `--timeout S` | PowerShell 侧超时，默认 180 |
| `--out DIR` | 把 `text.md` 和 `png/` 复制到指定目录 |
| `--check` | 报告 powershell / python / pypdfium2 / Word 路径与是否已在运行 |

退出码：`2` 用法或文件不存在，`3` Word 看不到源文件，`4` Word/PowerShell 失败，`5` 栅格化失败。

## 已知限制

- `text.md` 来自 `Content.Text`，**表格会被拍平**成一格一行，看不出行列关系；要行列信息得读 `word/document.xml`。
- 页脚页码、文本框里的文字不在 `Content.Text` 里，但在 PNG 里能看到。
- 批注、修订痕迹不单独提取。
- 老式 `.doc` 未验证（Word 能开，但 `Content.Text` 与导出行为未测）。
