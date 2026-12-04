/* Open Watcom C16, 8086, DOS small model. Arithmetic runs in inline ASM. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <dos.h>

volatile unsigned overflow_seen = 0;
volatile unsigned trap_count = 0;
unsigned result_bits = 0, arithmetic_flags = 0;
int left_value = 0, right_value = 0;
typedef void (__interrupt __far *vector_t)(void);
vector_t old_vector;

/* The compiler saves registers, establishes DS, and emits IRET. No DOS I/O. */
void __interrupt __far overflow_handler(void)
{
    overflow_seen = 1;
    ++trap_count;
}

void installed_marker(void) { __asm { nop } }
void restored_marker(void) { __asm { nop } }

void checked_add(void)
{
    __asm {
        mov ax,left_value
        mov bx,right_value
        add ax,bx
        pushf
        pop arithmetic_flags
        into
        mov result_bits,ax
    }
}

void checked_sub(void)
{
    __asm {
        mov ax,left_value
        mov bx,right_value
        sub ax,bx
        pushf
        pop arithmetic_flags
        into
        mov result_bits,ax
    }
}

/* Parse before installing the handler; all early errors leave INT 4 alone. */
int parse_word(const char *text, int *out)
{
    char *end;
    long value;
    errno = 0;
    value = strtol(text, &end, 10);
    if (!*text || *end || errno == ERANGE || value < -32768L || value > 32767L)
        return 0;
    *out = (int)value;
    return 1;
}

struct example { int a, b, subtract; };
static const struct example examples[] = {
    {32767,1,0}, {-32767-1,-1,0}, {-1,1,0}, {123,456,0},
    {32767,0,0}, {-32767-1,0,0}, {0,1,1}, {-32767-1,1,1},
    {32767,-1,1}, {-1,-1,1}, {30000,30000,0}, {-20000,-20000,0}
};
struct record {
    int a, b, subtract;
    unsigned bits, flags, traps, overflow;
    long exact;
};
static struct record records[12];

int main(int argc, char **argv)
{
    int a=0, b=0, subtract=0, single=0, restored;
    unsigned i, count, start_count;
    vector_t active, after;
    if (argc != 1) {
        if (argc != 4 || (strcmp(argv[1],"add") && strcmp(argv[1],"sub")) ||
            !parse_word(argv[2],&a) || !parse_word(argv[3],&b)) {
            puts("Usage: H9INTO [add|sub a b], signed integers -32768..32767.");
            return 1;
        }
        subtract = !strcmp(argv[1],"sub");
        single = 1;
    }
    count = single ? 1U : sizeof(examples)/sizeof(examples[0]);
    old_vector = _dos_getvect(4);
    _dos_setvect(4,overflow_handler);
    active = _dos_getvect(4);
    if (active != overflow_handler) {
        _dos_setvect(4,old_vector);
        puts("Cannot install INT 4 handler.");
        return 2;
    }
    installed_marker();
    /* No console or file I/O while our vector is installed. */
    for (i=0; i < count; ++i) {
        if (!single) {
            a=examples[i].a; b=examples[i].b; subtract=examples[i].subtract;
        }
        left_value=a; right_value=b;
        overflow_seen=0; start_count=trap_count;
        if (subtract) checked_sub(); else checked_add();
        records[i].a=a; records[i].b=b; records[i].subtract=subtract;
        records[i].bits=result_bits; records[i].flags=arithmetic_flags;
        records[i].traps=trap_count-start_count; records[i].overflow=overflow_seen;
        records[i].exact=subtract ? (long)a-(long)b : (long)a+(long)b;
    }
    _dos_setvect(4,old_vector);
    after=_dos_getvect(4);
    restored = (after == old_vector);
    restored_marker();
    puts("16-bit ADD/SUB + INTO; custom INT 4 handler");
    for (i=0; i<count; ++i) {
        printf("%d %c %d: bits=%04X CF=%u OF=%u traps=%u ",
            records[i].a,records[i].subtract?'-':'+',records[i].b,
            records[i].bits,records[i].flags&1U,(records[i].flags>>11)&1U,records[i].traps);
        if (records[i].overflow)
            printf("OVERFLOW; exact=%ld (outside signed 16-bit range)\n",records[i].exact);
        else
            printf("OK; result=%ld\n",records[i].exact);
    }
    printf("INT 4 restored: %s; total traps=%u\n",restored?"yes":"NO",trap_count);
    return restored ? 0 : 3;
}
