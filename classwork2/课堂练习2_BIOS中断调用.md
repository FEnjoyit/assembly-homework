# 课堂练习2：BIOS 中断调用

## 一、实验内容与运行方法

使用 BIOS 键盘中断 `INT 16H` 获取按键，用显示中断 `INT 10H` 输出对应字符。按左 Shift 或右 Shift 均结束程序，程序不调用 `INT 21H`。

源码为 [C2BIOS.ASM](src/C2BIOS.ASM)，可执行文件为 [C2BIOS.EXE](bin/C2BIOS.EXE)。在本机双击课程根目录的 `运行课堂练习2.cmd`，或进入课程 DOSBox 窗口输入 `c2bios`。从仓库下载本目录后，在 DOSBox 挂载该目录，运行 `bin\c2bios`。

程序清屏后显示提示，输入字母、数字和空格会立即回显；Enter 换行，Backspace 擦除当前行的前一个字符，在行首不再后退。F1、方向键等没有普通字符的按键不显示，其他控制字符忽略。Shift 本身是退出键，输入大写字母可使用 Caps Lock。

## 二、键盘查询和字符显示

| 中断及功能号 | 用途 | 主要参数或返回值 |
| --- | --- | --- |
| `INT 16H / AH=02H` | 查询键盘状态 | AL 的 bit 0 表示右 Shift，bit 1 表示左 Shift |
| `INT 16H / AH=01H` | 查询是否有键值 | ZF=1 表示缓冲区为空；有键值时返回 AX，暂不取走 |
| `INT 16H / AH=00H` | 读取已有键值 | AH 为扫描码，AL 为字符码 |
| `INT 10H / AH=00H, AL=03H` | 初始化显示 | 设置 80×25 彩色文本模式，使用第 0 页 |
| `INT 10H / AH=0EH` | 输出一个字符 | AL 为字符，BH=0；光标自动前进，必要时滚屏 |
| `INT 10H / AH=03H` | 查询光标 | BH=0，返回 DH 行号、DL 列号，用于限制行首退格 |

主循环先检查 Shift，再查询缓冲区，只有缓冲区非空才读取：

```asm
POLL_KEY:
    MOV AH,02H
    INT 16H
    TEST AL,03H
    JNZ FINISH
    MOV AH,01H
    INT 16H
    JZ POLL_KEY
    XOR AH,AH
    INT 16H
```

单独按 Shift 通常不会向普通键盘缓冲区放入字符。如果一开始就调用 AH=00H 等待字符，程序可能一直停在读键处，后面的 Shift 判断也就没有机会执行。因此空闲时也要持续检查状态位。`TEST AL,03H` 只检查最低两位，Caps Lock、Ctrl 等状态不会导致退出。[DOSBox-X 键盘 BIOS 实现](https://github.com/joncampbell123/dosbox-x/blob/master/src/ints/bios_keyboard.cpp)

读取键值以后，程序再检查一次 Shift，让这时新按下的 Shift 也能优先结束。AH=02H 会覆盖 AL，所以先 PUSH AX，查询和 TEST 后再 POP AX。POP 不改变标志位，既恢复了原字符，也保留了条件跳转需要的 ZF。

显示封装为 ECHO_CHAR、PUT_STRING 和 PUT_CHAR 三个过程。ECHO_CHAR 区分普通字符、回车和退格；PUT_STRING 遍历零结尾字符串；PUT_CHAR 调用 BIOS 电传输出。回车需要依次输出 `0DH` 和 `0AH`，退格则输出“退格、空格、退格”来擦除字符。PUT_CHAR 保存 AX、BX、BP，避免字符值和调用者的寄存器被覆盖，也照顾到部分 BIOS 滚屏时会改动 BP 的情况。[BIOS 电传输出接口](https://delorie.com/djgpp/doc/rbinter/id/11/1.html)

## 三、BIOS、DOS 与程序退出

BIOS 提供键盘、显示等较底层的服务。DOS 的 `INT 21H` 提供文件、设备、标准输入输出和进程管理等操作；具体设备访问可以经过 BIOS 或设备驱动，并非每个 DOS 功能都只是在转调某一个 BIOS 中断。

本程序直接通过 BIOS 输入和显示，因此没有使用 DOS 的字符输入、字符串输出功能，显示内容也不会随着普通的 `>` 重定向写进文本文件。测试中的输出记录取自显示内存。

BIOS 没有“结束一个 DOS 进程”的通用功能。本程序使用 EXE 的远返回方式退出：DOS 装入 EXE 时，DS 指向 PSP，先将这个段地址和偏移 0 压栈，随后才初始化自己的数据段。结束时 RETF 弹出这两个字，转到 PSP:0000，该位置的指令是 `INT 20H`。

```asm
; 程序入口
PUSH DS             ; 保存 PSP 段地址
XOR AX,AX
PUSH AX             ; 栈顶为偏移 0000，下一字为 PSP 段地址
MOV AX,DATASEG
MOV DS,AX
; ……主循环与所有过程调用……
RETF                ; 返回 PSP:0000，执行 INT 20H 结束 DOS 程序
```

`INT 20H` 属于 DOS 的旧式终止接口，不是 BIOS 中断。这条路径没有执行 `INT 21H` 指令；结束前必须保持栈平衡，不能把普通过程的返回地址或临时数据遗留在栈顶。程序自带 256 字节栈，装载时由 EXE 头设置 SS:SP。[DOSBox-X 的 DOS 中断实现](https://github.com/joncampbell123/dosbox-x/blob/master/src/dos/dos.cpp)

## 四、构建与调试结果

在 src 目录运行 `C2MAKE`，或依次执行：

```text
masm C2BIOS.ASM,C2BIOS.OBJ,C2BIOS.LST;
link C2BIOS.OBJ,C2BIOS.EXE,C2BIOS.MAP /MAP;
c2bios
```

MASM 5.00 汇编结果为零警告、零错误，LINK 3.60 链接成功。源码与生成的代码段均已检查，程序代码只使用 `INT 16H`、`INT 10H`，退出位置的机器码为 `CB`（RETF）。[汇编日志](logs/BUILD.LOG) · [代码清单](logs/C2BIOS.LST) · [地址映射](logs/C2BIOS.MAP)

自动检查在独立 DOSBox-X 中用 DEBUG 设置 BIOS 数据区的键值和状态位，再执行原程序的 BIOS 中断，读取寄存器并导出 `B800:0000` 起的 4000 字节文本显存。输入来自受控测试，字符显示和退出路径由实际 EXE 执行。

| 检查内容 | 结果 |
| --- | --- |
| 95 个可打印 ASCII 字符 | 全部按顺序显示，跨行正常 |
| 字母、数字、空格、Enter、Backspace | 正常回显、换行与擦除，行首退格不破坏首列 |
| F1、方向键、Ctrl+C | 不显示无对应普通字符的键值，继续运行 |
| Caps Lock 状态下的 `A` | 显示大写字符，继续运行 |
| 缓冲区为空，左 Shift / 右 Shift / 两者同时按下 | 三种状态均走退出分支，无需再按字符键 |
| 缓冲区有字符时按 Shift | 优先退出，尚未读取的字符仍在缓冲区 |
| 读出字符后、显示前出现 Shift 状态 | 第二次状态检查生效，该字符不回显 |
| Ctrl、Alt、Caps Lock 等其他状态 | 不误判为 Shift |

回显测试中依次输入 `abc 123`、回车、行首退格、`xyz`、退格、`-`，再经过无字符键及 Caps Lock 大写输入，得到：

```text
BIOS keyboard: type characters; either Shift exits.
abc 123
xy-A
```

记录见 [ECHO.DBG](logs/ECHO.DBG)、[显存文字导出](output/ECHO.txt) 和 [原始显存](logs/ECHO.BIN)。Shift 退出后显示 `Shift pressed. Bye!`，再返回 DOS。

左 Shift 的单步记录如下，数值为十六进制：

| 停止位置 | 关键寄存器或指令 |
| --- | --- |
| EXE 刚装入 | DS=`0DF0`，SS=`0E00`，SP=`0100` |
| 主循环开始 | CS:IP=`0E15:0014`，SP=`00FC` |
| 状态查询返回 | AX=`0202`，AL 的 bit 1 为 1 |
| RETF 前 | CS:IP=`0E15:003B`，SP=`00FC`；栈顶为 `0000,0DF0` |
| 单步执行 RETF 后 | CS:IP=`0DF0:0000`，SP=`0100`，当前位置为 `CD20 INT 20` |
| 继续执行 | `Program terminated normally (0000)` |

右 Shift 返回 AL=`01H`，两者同时按下返回 AL=`03H`，最后都经过同一条退出路径。[左 Shift](logs/LEFT.DBG) · [右 Shift](logs/RIGHT.DBG) · [同时按下](logs/BOTH.DBG)

本次检查 **169/169 项通过**，详见 [验证结果](验证结果.json)。在仓库根目录执行 `python classwork2/tests/verify.py` 可重新构建并验证。DEBUG 输入脚本保存在 logs 目录中；运行时段地址可能变化，代码偏移以当前 MAP 为准。

## 五、调试笔记

我先把“有字符输入”和“只按 Shift”分开检查。普通字母能显示，还不能说明退出判断正确，因为 Shift 不会像字母一样进入普通键盘缓冲区。我把缓冲区设为空，再分别检查左右 Shift，看到 AL 返回 02H 和 01H，程序都能直接走到结束位置。没有按键时，AH=01H 返回 ZF=1，随后确实回到状态查询，没有停在读取字符那里。

另一个需要留意的地方是 AL 的用途。读键以后 AL 是字符码，再查一次键盘状态，它就变成状态位了。我在 KEY_READ 处看 AX，再继续到 ECHO_DONE 核对，确认 PUSH、POP 以后原字符还在。退格也单独检查了两次：一次在行中擦除 `z`，一次在刚换行的行首。只看光标往左移动不够，还要检查原字符是否真的被空格覆盖。

退出部分我没有只看屏幕上的 Bye，而是在 RETF 前停下来检查栈顶。保存的是偏移 0000 和 PSP 段地址，单步后 CS 确实变为原来的 PSP，SP 也从 00FC 恢复到 0100，再执行 INT 20H 正常结束。这样才把“显示了结束提示”和“进程真正返回 DOS”两件事都核对了。

## 六、实验心得

这次我感觉，键盘输入不仅是读一个字符。扫描码、字符码和 Shift 状态各有用途：普通字符从缓冲区取，Shift 要从状态位判断，功能键也可能没有可显示的字符。以后写输入循环时，我会先分清哪些操作会等待、哪些只是查询，再考虑退出条件放在哪里。

直接使用 BIOS 后，换行、擦除和输出位置这些细节需要自己处理，也更容易看清程序实际做了什么。退出时还要回到 DOS 的进程管理接口，说明 BIOS 和 DOS 的职责不能混在一起。通过这次栈的单步记录，我也把之前学过的远返回和 PSP 联系了起来，RETF 弹出的两个字终于有了具体去处。
