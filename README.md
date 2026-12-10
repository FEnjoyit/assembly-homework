# 8086 汇编课程作业

课后作业与课堂练习分别编号，每题独立放在一个子目录，包含源码、可执行程序和 Markdown 报告。报告记录运行结果、调试过程和学习心得，并链接到原始记录。

| 作业 / 练习 | 内容 | 报告 | 源码 | EXE |
| --- | --- | --- | --- | --- |
| [作业1](homework1/) | Hello world：传统汇编链接、DEBUG 反汇编、直接写内存执行、程序结构与寄存器 | [Markdown](homework1/作业1_报告.md) | [src](homework1/src/) | [bin](homework1/bin/) |
| [作业2](homework2/) | a–z 字母表，每行13个：LOOP、条件跳转、C 实现及真实反汇编注释 | [Markdown](homework2/作业2_报告.md) | [src](homework2/src/) | [bin](homework2/bin/) |
| [作业3](homework3/) | 求和：寄存器、数据段、栈保存结果，输入1～100及 C 反汇编 | [Markdown](homework3/作业3_求和.md) | [src](homework3/src/) | [bin](homework3/bin/) |
| [作业4](homework4/) | 九九乘法表、过程调用、9×9 数据纠错及 C 反汇编 | [Markdown](homework4/作业4_乘法指令和过程调用.md) | [src](homework4/src/) | [bin](homework4/bin/) |
| [作业5](homework5/) | 递归求斐波那契数，支持 1～100、栈跟踪及 C 反汇编 | [Markdown](homework5/作业5_递归调用.md) | [src](homework5/src/) | [bin](homework5/bin/) |
| [作业6](homework6/) | 月历：1900～2099、三种传参、双代码段、远调用与跳转及 C 反汇编 | [Markdown](homework6/作业6_输出日历.md) | [src](homework6/src/) | [bin](homework6/bin/) |
| [作业7](homework7/) | 多模块月历：五个源文件、共用宏、近/远调用与栈的单步对比 | [Markdown](homework7/作业7_多模块输出日历.md) | [src](homework7/src/) | [bin](homework7/bin/) |
| [作业8](homework8/) | 工资计算：21 年数据、16 字节记录、32 位除法与四列输出 | [Markdown](homework8/作业8_工资计算.md) | [src](homework8/src/) | [bin](homework8/bin/) |
| [作业9](homework9/) | C 内联汇编、INTO、重写 4 号中断、溢出报告及原向量恢复 | [Markdown](homework9/作业9_重写溢出中断服务程序.md) | [src](homework9/src/) | [bin](homework9/bin/) |
| [课堂练习1](classwork1/) | 进制转换：1至2位十六进制转十进制，追加十进制转十六进制 | [Markdown](classwork1/课堂练习1_进制转换.md) | [src](classwork1/src/) | [bin](classwork1/bin/) |
| [课堂练习2](classwork2/) | BIOS 中断：键盘读取、字符回显、左右 Shift 退出，不调用 INT 21H | [Markdown](classwork2/课堂练习2_BIOS中断调用.md) | [src](classwork2/src/) | [bin](classwork2/bin/) |
| [期末项目](final-xiangqi/) | 弈间：驻留式中国象棋，F12 弹出 VGA 图形界面，主菜单选模式，双人对弈或初级、中级、高级三档人机对弈，棋谱保存与复盘，六关残局闯关，键盘鼠标都能下，对局中可开推演沙盘，完整规则、中文记谱、棋钟与音效 | [Markdown](final-xiangqi/期末项目_弈间象棋.md) | [src](final-xiangqi/src/) | [bin](final-xiangqi/bin/) |

## 运行环境

目标为 **8086 指令、16 位 DOS**，在 DOSBox-X 中运行。汇编工具为 MASM 5.00 / LINK 3.60，调试器为 FreeDOS DEBUG 2.50，C 编译器为 Open Watcom C16。版本、配置和安装方式见 [环境说明](environment/README.md)。

各次作业包含源码、16 位 DOS EXE 和 Markdown 报告。EXE 在 DOSBox 内运行；挂载路径和运行时段地址按实际环境确定。

以作业1为例，在 DOSBox 中把下载的 `homework1` 文件夹挂载为 D 盘：

```text
mount d "C:\path\to\assembly-homework\homework1"
d:
bin\a1lea
bin\a1off
debug < src\a1mem.dbg
```

`debug` 必须位于 DOSBox 的搜索路径中；若工具挂载在其他盘，请用它的完整 DOS 路径。传统方式重编译时，进入 `src` 后运行 `a1build`；作业2同理挂载 `homework2`，使用 `bin\a2loop`、`bin\a2jump`、`bin\a2c` 运行。

## 目录约定

```text
homework1/          第一次作业
  src/             ASM、DEBUG 命令文件、DOS 批处理
  bin/             链接后的 EXE
  logs/            真实汇编、链接、DEBUG 输出及 LST/MAP
  作业1_报告.md
homework2/          第二次作业
  src/             两份 ASM、一份 C 和 DOS 批处理
  bin/             三份 DOS EXE
  output/          三份实际输出
  logs/            编译与调试记录
  作业2_报告.md
homework3/          第三次作业：求和
  src/             四份 ASM、公共输出子程序和 C 源码
  bin/             五份 DOS EXE
  output/          固定输出和输入版运行记录
  logs/            编译、链接、DEBUG 和输入测试记录
  tests/           编译与验证脚本
  作业3_求和.md
  C反汇编_逐行注释.md
homework4/          第四次作业：乘法指令和过程调用
  src/             汇编和 C 源码
  bin/             五份 DOS EXE
  logs/            编译、DEBUG 和逐格测试记录
  output/          乘法表和纠错输出
  作业4_乘法指令和过程调用.md
  C反汇编_逐行注释.md
homework5/          第五次作业：递归调用
  src/             汇编和 C 源码
  bin/             两份 DOS EXE
  logs/            编译、CALL/RET 跟踪、栈峰值与反汇编
  output/          运行示例
  作业5_递归调用.md
  C反汇编_逐行注释.md
homework6/          第六次作业：输出日历
  src/             汇编月历、C 月历、跳转练习和编译批处理
  bin/             三份 DOS EXE
  logs/            编译、跨段调用、跳转及全部月份检查记录
  output/          月历和输入重试示例
  tests/           验证脚本与短跳转范围练习
  作业6_输出日历.md
  C反汇编_注释.md
homework7/          第七次作业：多模块实现输出日历
  src/             五个独立 ASM、共用宏和构建批处理
  bin/             链接后的 H7CAL.EXE
  logs/            各模块汇编、链接、宏展开及调用跟踪
  output/          月历与输入重试示例
  tests/           构建、全部月份与 CALL/RET 验证脚本
  作业7_多模块输出日历.md
homework8/          第八次作业：工资计算
  src/             主程序、数据、建表、显示、除法五个模块
  bin/             链接后的 H8PAY.EXE
  logs/            编译、表内存、除法单步和边界测试记录
  output/          21 年数据及边界用例输出
  tests/           构建与验证脚本
  作业8_工资计算.md
homework9/          第九次作业：重写溢出中断服务程序
  src/             C 内联汇编与构建批处理
  bin/             H9INTO.EXE
  output/          12 组加减运算演示
  logs/            反汇编、INTO/IRET 现场与向量恢复记录
  tests/           算术边界、输入和中断路径验证脚本
  作业9_重写溢出中断服务程序.md
classwork1/         课堂练习1，独立编号
  src/             两份 ASM 和编译批处理
  bin/             两份 DOS EXE
  output/          实际运行示例
  logs/            汇编、链接及逐用例测试记录
  tests/           测试脚本
  课堂练习1_进制转换.md
classwork2/         课堂练习2：BIOS 中断调用
  src/             BIOS 键盘回显程序与构建批处理
  bin/             C2BIOS.EXE
  output/          实际显存的文字导出
  logs/            汇编、链接、键盘状态与 PSP 退出调试记录
  tests/           BIOS 输入与显示验证脚本
  课堂练习2_BIOS中断调用.md
final-xiangqi/      期末项目：弈间 · 驻留式中国象棋
  src/             八个汇编模块、九个包含文件和构建批处理
  bin/             链接后的 YIJIAN.EXE
  images/          由显存转储渲染的运行截图
  logs/            汇编与链接记录、规则对照、人机对照、驻留场景检查和 DEBUG 记录
  tests/           规则与电脑对手的参考实现、残局证明、字模与示例棋谱生成、测试程序与验证脚本
  samples/         示例棋谱 YIJIAN0.YJR
  PROJECT_PLAN.md
  期末项目_弈间象棋.md
  答辩演示.md
environment/       共用环境说明
```

课后作业使用 `homework1`、`homework2`、`homework3` 等目录；课堂练习使用 `classwork1`、`classwork2`、`classwork3` 等目录，各自顺序编号，并在本页增加入口。

## 验证

- 作业1：[23/23 项通过](homework1/验证结果.json)，传统方式与直接写内存方式均输出 `Hello world!` 并正常退出。
- 作业2：[30/30 项通过](homework2/验证结果.json)，三个版本输出逐字节一致，每行13个字母。
- 作业3：[155/155 项通过](homework3/验证结果.json)，四个固定版本均输出5050，122个输入用例全部通过，并核对三种累计位置与栈恢复。
- 作业4：[271/271 项通过](homework4/验证结果.json)，乘法表输出45项，三种纠错实现均正确定位5处错误，并通过81个位置的逐格验证。
- 作业5：[255/255 项通过](homework5/验证结果.json)，两种递归实现覆盖全部 1～100，记录 18 次调用和返回及最大输入的栈峰值。
- 作业6：[4856/4856 项通过](homework6/验证结果.json)，两种实现覆盖全部 2400 个月份，并检查输入重试、三种传参、远调用返回和跳转范围。
- 作业7：[2465/2465 项通过](homework7/验证结果.json)，多模块程序覆盖全部 2400 个月份，记录近调用、远调用和宏的 16 个观察点，并与作业6输出对照。
- 作业8：[453/453 项通过](homework8/验证结果.json)，核对全部 21 行表布局和四列输出，并验证 32 位除法、十进制转换及溢出边界。
- 作业9：[193/193 项通过](homework9/验证结果.json)，验证 162 组算术用例、7 组非法参数，以及 INTO、IRET、寄存器和原中断向量恢复。
- 课堂练习1：[795/795 项通过](classwork1/验证结果.json)，787个输入用例通过，覆盖全部 `00～FF` 数值、十进制边界和非法输入重试。
- 课堂练习2：[169/169 项通过](classwork2/验证结果.json)，覆盖 95 个可打印字符、回车退格、键盘状态、左右 Shift 单独退出与 PSP 返回路径。
- 期末项目：[1127/1127 项通过](final-xiangqi/验证结果.json)，规则引擎在 42 个局面上与 Python 参考实现逐着一致（开局 perft 3 为 79666）；三档电脑的选招与 Python 参考搜索核对，相邻难度各下 16 局对抗统计强弱，六关残局每关穷举证明限着内必杀；驻留程序覆盖真实按键弹出、主菜单、走子、收放、恢复原屏、卸载、菜单与推演沙盘接口场景、鼠标场景和鼠标驱动状态的逐字节归还、长将判负、人机对弈，残局闯关的过关、失败、重试与进度存盘，以及棋谱的保存、启动脚本的自动写盘、重新安装后读回与复盘。

运行和反汇编记录保留在各作业的 `logs` 中，包含对应源码和 EXE 的校验值。
