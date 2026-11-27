; Shared data module; definitions exist only here.
DATASEG SEGMENT PARA PUBLIC 'DATA'
    PUBLIC YEAR,MONTH,DAYS,WEEKDAY,YPROMPT,MPROMPT,BADMSG
    PUBLIC HEADER,INPUTBUF,MONTHLEN,NAMES
    YEAR DW 0
    MONTH DW 0
    DAYS DW 0
    WEEKDAY DW 0
    YPROMPT DB 'Please input year (1900-2099): $'
    MPROMPT DB 'Please input month (1-12): $'
    BADMSG DB 'Invalid input. Please try again.',13,10,'$'
    HEADER DB 'Su Mo Tu We Th Fr Sa',13,10,'$'
    INPUTBUF DB 80,0,80 DUP (0)
    MONTHLEN DB 31,28,31,30,31,30,31,31,30,31,30,31
    NAMES DW OFFSET JAN,OFFSET FEB,OFFSET MAR,OFFSET APR
          DW OFFSET MAY,OFFSET JUN,OFFSET JUL,OFFSET AUG
          DW OFFSET SEP,OFFSET OCT,OFFSET NOV,OFFSET DECEM
    JAN DB 'January$'
    FEB DB 'February$'
    MAR DB 'March$'
    APR DB 'April$'
    MAY DB 'May$'
    JUN DB 'June$'
    JUL DB 'July$'
    AUG DB 'August$'
    SEP DB 'September$'
    OCT DB 'October$'
    NOV DB 'November$'
    DECEM DB 'December$'
DATASEG ENDS
END
