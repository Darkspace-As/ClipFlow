# 固定对照组

首轮候选使用 [Build 15 的代码](https://github.com/Darkspace-As/ClipFlow/commit/59ad0ff4a321da5bb35731532f6edf08288e4afd) 和 [模拟器采集作业](https://github.com/Darkspace-As/ClipFlow/actions/runs/52243302568)。按同一机型、中文、浅色、默认字号、离线样本与固定页名采集。记录运行结果后再归档，不能把脚本清单当成截图。

| 文件名 | 对应原图 | 对照内容 |
|---|---|---|
| glass.png、folders.png、search.png | 6474、6476、6477 | 统一底部控制层、三页左右工具、加号 |
| capture.png | 6660、6659 | 输入态能看见原页面，单行输入栏紧贴键盘 |
| focus.png、paper.png、stream.png | 6469、6472、6495 | 内容可变，导航顺序和玻璃控制层不变 |
| sidebar.png、reader.png、stats.png、settings.png | 6470、6473、6486、6489 | 分层、返回与信息密度 |
| emptyGlass.png、emptyFocus.png、emptyPaper.png、emptyStream.png | 对应四主题 | 空库无教学卡，无多余入口 |
| dock.mp4 | 实际运行交互 | 逐帧检查按压、切换、键盘、双击和长按 |

反例为用户的 Build 14 实测图 IMG_6662.png。键盘弹出时白色弹窗遮住页面，网址行与键盘间有大块空白。该图仅在用户提供的原图中查阅。不能将其作为正常输入态的视觉基准。

## Build 16 固定实测对照组

[模拟器记录](https://github.com/Darkspace-As/ClipFlow/actions/runs/52248249746) 使用 1206 × 2622 的 iOS 26 模拟器和离线样本。前三项仅转换图片格式，第四项取自实际点加号后录屏的第 163 秒。首次启动键盘教学会覆盖按键区域，故使用键盘正常出现的运行帧。以下用作后续差异检查，尚未经用户确认。

| 首页 | 文件夹 | 搜索 | 输入 |
|---|---|---|---|
| ![首页](build16/glass.jpg) | ![文件夹](build16/folders.jpg) | ![搜索](build16/search.jpg) | ![输入](build16/keyboard.png) |

输入态保留首页，输入条底部距可见键盘上边缘约 6 pt。对照 6660，右侧按用户要求保留粘贴，文件夹选择收为图标。此前直接用文字下沿到键盘按键区的距离判断失败，因该距离包含系统候选栏和框内边距。实测画面与自动化断言分别留档，不能用一项代替另一项。
