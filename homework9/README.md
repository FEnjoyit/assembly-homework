# 作业9：重写溢出中断服务程序

C 内联汇编执行 16 位 ADD/SUB 与 INTO，自定义 INT 4 服务程序记录溢出，IRET 返回后恢复原向量并输出结果。检测过程不使用 JO、JNO。

- [实验报告](作业9_重写溢出中断服务程序.md)：CF/OF、向量安装与恢复、栈跟踪、语言层面的区别、调试笔记和实验心得。
- [C 内联汇编源码](src/H9INTO.C) · [DOS EXE](bin/H9INTO.EXE) · [构建批处理](src/H9MAKE.BAT)
- [演示输出](output/DEMO.txt) · [真实反汇编](logs/H9INTO.TXT) · [INTO/IRET 跟踪](logs/ADDOV.DBG)
- [193 项验证结果](验证结果.json) · [验证脚本](tests/verify.py)

本机双击课程根目录的 `运行作业9.cmd`，或在课程窗口输入 `h9into`。默认演示 12 组加减运算；指定参数可运行 `h9into add 32767 1` 或 `h9into sub -32768 1`。两个输入均须处于 -32768～32767。

独立下载本目录后，在 DOSBox 挂载目录，运行 `bin\h9into`。Windows 不能直接运行此 16 位 DOS EXE。
