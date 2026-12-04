# 课堂练习2：BIOS 中断调用

用 `INT 16H` 读取键盘，用 `INT 10H` 显示字符；任一 Shift 键结束程序。输入、显示与退出均不调用 `INT 21H`，退出采用 RETF 返回 PSP 的 INT 20H 入口。

- [实验报告](课堂练习2_BIOS中断调用.md)：实现说明、调试记录、调试笔记和实验心得。
- [汇编源码](src/C2BIOS.ASM) · [可执行程序](bin/C2BIOS.EXE) · [构建脚本](src/C2MAKE.BAT)
- [回显结果](output/ECHO.txt) · [左 Shift 调试](logs/LEFT.DBG) · [右 Shift 调试](logs/RIGHT.DBG)
- [169 项验证结果](验证结果.json) · [验证脚本](tests/verify.py)

本机双击课程根目录的 `运行课堂练习2.cmd`，或在课程窗口输入 `c2bios`。独立下载本目录后，在 DOSBox 中挂载目录，运行 `bin\c2bios`；进入 src 运行 `C2MAKE` 可重新构建。

Enter 换行，Backspace 擦除当前行的前一个字符。Shift 用于退出，输入大写可开 Caps Lock。验证脚本通过 BIOS 数据区提供受控键值与状态，再执行真实中断并导出显存。
