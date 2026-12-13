module mod_a;
extern ls_bit64 ls_print_str:(ls_bit64)s,n:(ls_bit64)n;
open ls_bit64 a_greet:(ls_bit64)v){ 
    ls_print_str:"A says:",n:7; 
    return v;
}
