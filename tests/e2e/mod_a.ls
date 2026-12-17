module mod_a;
extern ls_bit64 ls_emit_print_str:(ls_bit8 *)s_ptr;
open ls_bit64 a_greet:(ls_bit64)v{ 
    ls_emit_print_str:"A says:"; 
    return v;
}
