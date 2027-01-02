; src/js/vm.asm - Pure x86-64 JavaScript Engine, DOM, Canvas 2D & WASM Bindings
; Zero libc, zero external libraries.

%include "syscall.inc"
%include "abi.inc"

extern mem_alloc_pages, mem_free_pages, mem_copy, mem_zero
extern arena_strdup
extern sys_write_all, sys_now_us
extern sys_socket, sys_connect, sys_close, sys_poll, sys_read, sys_getrandom
extern str_len, str_eq, str_eq_ci, str_casecmp, str_find_substr
extern i64_to_dec, u64_to_hex, dec_to_i64, hex_to_u64, url_resolve
extern http_fetch, http_response_free, http_cookie_get, http_cookie_get_path, http_cookie_set
extern dns_resolve, tls_connect, tls_write, tls_read, tls_close, base64_encode
extern dom_create_node, dom_append_child, dom_remove_child, dom_tag_from_name
extern dom_get_attr, dom_set_attr, dom_get_by_id, dom_query_selector, dom_query_selector_all
extern dom_get_text_content, dom_set_text_content
extern dom_set_inner_html, dom_get_outer_html
extern dom_attach_shadow, dom_get_shadow_root, dom_get_shadow_host
extern css_parse_inline_prop, css_parse_color
extern canvas_create, canvas_find_by_node, canvas_get_info, canvas_set_fill_style
extern canvas_fill_rect, canvas_clear_rect, canvas_fill_text, canvas_put_rgba
extern webgl_init_canvas, webgl_clear, webgl_set_mvp, webgl_set_light
extern webgl_set_wireframe, webgl_draw_triangles, webgl_draw_preset
extern audio_add_osc, audio_get_waveform, audio_reset
extern wasm_instantiate, wasm_call_export, wasm_get_memory, wasm_free
extern js_jit_call_fn, js_jit_bench, js_jit_free
extern regex_test, regex_find, regex_replace, regex_get_captures
extern es_init_vm, es_lookup_builtin, es_exec_ctor, es_exec_ns_method
extern es_exec_hobj_ext, es_exec_arr_ext, es_exec_str_ext, es_exec_num_method
extern es_exec_fn_method, es_call_native_fn, es_get_obj_prop
extern es_dom_get_prop, es_dom_set_prop, es_dom_method, es_doc_get_prop, es_doc_method, es_qsa_split
extern es_dispatch_event, es_add_ev_listener, es_remove_ev_listener
extern es_style_method, es_dataset_get, es_dataset_set, es_symbol_desc
extern g_proto_prom, es_rtc_poll_all, g_rtc_peer_count
extern g_proto_map, g_proto_set, g_proto_regexp, es_throw_err, es_nfn_length
extern g_proto_node_base, g_proto_docfrag, g_proto_shadow, g_proto_gen
extern g_math_hobj, g_json_hobj
extern es_webgpu_make_ctx
extern es_ce_on_connect, es_ce_on_disconnect, es_ce_on_attr, es_ce_upgrade_if_defined, es_mse_on_video_src
extern es_template_get_frag, es_dom_insert_before
extern js_run_module, js_module_reset

; ============================================================================
; VM Value Types & Built-in Object IDs
; ============================================================================
%define JVT_NULL        0       ; VAL_DATA=0 -> undefined, VAL_DATA=1 -> null
%define JVT_INT         1
%define JVT_STR         2
%define JVT_BOOL        3
%define JVT_NODE        4
%define JVT_FN          5
%define JVT_OBJ         6
%define JVT_FLOAT       7
%define JVT_HOBJ        8
%define JVT_ARR         9
%define JVT_BYTES       10
%define JVT_CTX2D       11
%define JVT_WASM        12
%define JVT_WS          13
%define JVT_WEBGL       14
%define JVT_AUDIOCTX    15
%define JVT_SYMBOL      16
%define JVT_BIGINT      17
%define JVT_NATIVE_FN   18
%define JVT_ACCESSOR    19

; Built-in singleton/callable handles (stored in VAL_DATA when VAL_TYPE == JVT_OBJ)
%define OBJ_DOCUMENT        1
%define OBJ_CONSOLE         2
%define OBJ_STYLE           3
%define OBJ_JIT_BENCH       4
%define OBJ_MATH            5
%define OBJ_JSON            6
%define OBJ_WINDOW          7
%define OBJ_WASM_NS         8
%define OBJ_CLASSLIST       9
%define OBJ_FETCH_FN        10
%define OBJ_SETTIMEOUT_FN   11
%define OBJ_RAF_FN          12
%define OBJ_PARSEINT_FN     13
%define OBJ_PARSEFLOAT_FN   14
%define OBJ_UINT8ARRAY_CTOR 15
%define OBJ_LOCALSTORAGE    16
%define OBJ_WEBSOCKET_CTOR  17
%define OBJ_AUDIOCTX_CTOR   18
%define OBJ_OFFLINEAUDIO_CT 19
%define OBJ_AUDIO_DEST      20
%define OBJ_PROMISE_CTOR    21
%define OBJ_MAP_CTOR        22
%define OBJ_SET_CTOR        23
%define OBJ_ARRAYBUF_CTOR   24
%define OBJ_INT32ARRAY_CTOR 25
%define OBJ_FLOAT64ARRAY_CT 26
%define OBJ_REGEXP_CTOR     27
%define OBJ_URL_CTOR        28
%define OBJ_URLSP_CTOR      29
%define OBJ_FORMDATA_CTOR   30
%define OBJ_MUTOBS_CTOR     31
%define OBJ_PROM_RESOLVE_FN 32
%define OBJ_PROM_REJECT_FN  33
%define OBJ_OBJECT_NS       34
%define OBJ_ARRAY_NS        35
%define OBJ_SYMBOL_CTOR     36
%define OBJ_ERROR_CTOR      42
%define OBJ_TYPEERROR_CTOR  43
%define OBJ_RANGEERROR_CTOR 44
%define OBJ_SYNTAXERR_CTOR  45
%define OBJ_REFERROR_CTOR   46
%define OBJ_DATASET         68
%define OBJ_FLOAT32ARRAY_CT 90

; LValue kinds
%define LV_NONE         0
%define LV_VAR          1
%define LV_DOC_TITLE    2
%define LV_NODE_PROP    3
%define LV_STYLE_PROP   4
%define LV_OBJ_PROP     5
%define LV_ARR_ELEM     6
%define LV_BYTES_ELEM   7
%define LV_CTX2D_PROP   8
%define LV_DOC_COOKIE   9
%define LV_WS_PROP      10
%define LV_INT32_ELEM   11
%define LV_F64_ELEM     12
%define LV_FN_PROP      13
%define LV_DATASET_PROP 14
%define LV_DOC_EXPANDO  15
%define LV_ARR_LEN      16
%define LV_F32_ELEM     17
%define LV_ARR_PROP     18

; JsVal (24 bytes)
%define VAL_TYPE        0       ; dword
%define VAL_EXTRA       4       ; dword (node_idx for OBJ_STYLE/OBJ_CLASSLIST/OBJ_DATASET)
%define VAL_DATA        8       ; qword (int64, f64 bits, ptr, id, WasmInstance*)
%define VAL_LEN         16      ; qword (str/bytes len)
%define VAL_SIZE        24

; LValue (24 bytes)
%define LV_KIND         0       ; dword
%define LV_NODE_IDX     4       ; dword (node_idx / obj_id / arr_id / canvas_id / bytes_len)
%define LV_NAME_PTR     8       ; qword (name_ptr / bytes_ptr / arr_idx)
%define LV_NAME_LEN     16      ; qword (name_len / bytes_idx)
%define LV_SIZE         24

; Postfix Frame Layout (shared across js_call_val & postfix helpers)
%define PF_ARGS     0           ; 16 * 24 = 384
%define PF_OBJ      384         ; 24
%define PF_LV       408         ; 24
%define PF_MPTR     432         ; 8
%define PF_MLEN     440         ; 8
%define PF_ARGC     448         ; 8
%define PF_P1       456         ; 8
%define PF_L1       464         ; 8
%define PF_P2       472         ; 8
%define PF_L2       480         ; 8
%define PF_IS_NEW   488         ; 4 (saved VM_IN_NEW before parsing args)
%define PF_SCRATCH  520         ; 1024
%define PF_FRAME    1552

; JsVar (64 bytes)
%define VAR_NAME        0       ; 32 bytes
%define VAR_NAME_LEN    32      ; dword
%define VAR_SCOPE       36      ; dword
%define VAR_VAL         40      ; JsVal (24 bytes)
%define VAR_SIZE        64
%define VM_MAX_VARS     8192

; JsFunc (384 bytes, max 2048) — first 184 bytes locked to jit.asm FnInfo!
%define FN_NAME         0       ; 32 bytes
%define FN_NAME_LEN     32      ; dword
%define FN_PARAM_COUNT  36      ; dword
%define FN_BODY_PTR     40      ; qword
%define FN_BODY_LEN     48      ; qword
%define FN_PARAMS       56      ; 16 * 16 = 256 bytes (56..311)
%define FN_ENV_ID       312     ; dword (-1 if global scope 0)
%define FN_FLAGS        316     ; dword (bit0=arrow expr, bit1=async, bit2=rest, bit3=param_src, bit4=bound)
%define FN_OBJ_ID       320     ; dword (lazy backing HOBJ id, -1 until allocated)
%define FN_REST_IDX     324     ; dword (-1 if none)
%define FN_BOUND_TARGET 328     ; dword
%define FN_BOUND_ARGS   332     ; dword (arr_id or -1)
%define FN_BOUND_THIS   336     ; JsVal (24 bytes)
%define FN_PARAM_SRC_PTR 360    ; qword
%define FN_PARAM_SRC_LEN 368    ; qword
%define FN_BOUND_IS_NAT 376     ; dword
%define FN_HOME_CLS     380     ; dword (1-indexed [[HomeObject]] class HOBJ id, 0=none)
%define FN_SIZE         384
%define FN_FLAG_EXPR    1
%define FN_FLAG_ASYNC   2
%define FN_FLAG_STRICT  32
%define FN_FLAG_REST    4
%define FN_FLAG_PSRC    8
%define FN_FLAG_BOUND   16
%define FN_FLAG_ARGS_CHK 64
%define FN_FLAG_USES_ARGS 128
%define FN_FLAG_ARROW   256
%define FN_FLAG_GEN     512
%define VM_MAX_FUNCS    1048576
%define FN_MAX_PARAMS   16

; JsListener (8 bytes, max 64)
%define LST_NODE_IDX    0       ; dword
%define LST_FN_IDX      4       ; dword
%define LST_SIZE        8
%define VM_MAX_LSTS     64

; KeyListener (8 bytes, max 16)
%define KLST_TYPE       0       ; dword (1=keydown, 2=keyup)
%define KLST_FN_IDX     4       ; dword
%define KLST_SIZE       8
%define VM_MAX_KEY_LSTS 16

; JsTimer (32 bytes, max 64)
%define TMR_ACTIVE      0       ; dword
%define TMR_FN_IDX      4       ; dword
%define TMR_DUE_MS      8       ; qword
%define TMR_INTERVAL_MS 16      ; qword
%define TMR_ID          24      ; dword
%define TMR_IS_INTERVAL 28      ; dword
%define TMR_SIZE        32
%define VM_MAX_TIMERS   512

; Tracked mmap block (16 bytes, max 1024)
%define MMAP_PTR        0       ; qword
%define MMAP_LEN        8       ; qword
%define MMAP_SIZE       16
%define VM_MAX_MMAPS    1024

; Tracked WasmInstance* (8 bytes, max 16)
%define VM_MAX_WASMS    16

; Shared Lexical Scope Frame JsScope (32 bytes, max 65536)
%define SCP_PARENT      0       ; dword (-1 for global scope 0)
%define SCP_COUNT       4       ; dword
%define SCP_CAP         8       ; dword
%define SCP_FLAGS       12      ; dword (bit0=active, bit1=fn_scope)
%define SCP_VARS_PTR    16      ; qword (JsVar* array in arena/mmap)
%define SCP_HASH_PTR    24      ; qword (lazy open-addressed hash table: [0]=mask, [8+4*i]=var_idx+1)
%define SCP_SIZE        32
%define VM_MAX_SCOPES   2097152

; Heap Object JsHeapObj (3872 bytes, max 4096)
%define OBJF_ACTIVE         0x01
%define OBJF_PROMISE        0x02
%define OBJF_RESPONSE       0x04
%define OBJF_SELF_RESOLVE   0x08
%define OBJF_AUDIONODE      0x10
%define OBJF_REJECTED       0x20
%define OBJF_PENDING        0x40
%define OBJF_CLASS          0x80
%define OBJF_MAP            0x100
%define OBJF_SET            0x200
%define OBJF_REGEXP         0x400
%define OBJF_URL            0x800
%define OBJF_URLSP          0x1000
%define OBJF_FORMDATA       0x2000
%define OBJF_MUTOBS         0x4000
%define OBJF_ARRAYBUF       0x8000
%define OBJF_PROXY          0x00010000
%define OBJF_WEAKMAP        0x00020000
%define OBJF_WEAKSET        0x00040000
%define OBJF_FROZEN         0x00080000
%define OBJF_ERROR          0x00100000
%define OBJF_EVENT          0x00200000

; localStorage KV entry (320 bytes, 64 entries in .bss)
%define LS_ACTIVE           0
%define LS_KEY_LEN          4
%define LS_VAL_LEN          8
%define LS_KEY              16          ; 64 bytes
%define LS_VAL              80          ; 240 bytes
%define LS_ENTRY_SIZE       320
%define LS_MAX_ENTRIES      64

; WebSocket client slot (512 bytes, 8 slots in .bss)
%define WS_VM_PTR           0           ; qword
%define WS_FD               8           ; dword (-1 if closed)
%define WS_IS_TLS           12          ; dword (1=wss, 0=ws)
%define WS_STATE            16          ; dword (0=connecting, 1=open, 2=closing, 3=closed)
%define WS_ONOPEN_FN        20          ; dword (-1 if none)
%define WS_ONMSG_FN         24          ; dword (-1 if none)
%define WS_ONCLOSE_FN       28          ; dword (-1 if none)
%define WS_OPEN_FIRED       32          ; dword
%define WS_TLS_OFF          64          ; TlsConn (448 bytes)
%define WS_SLOT_SIZE        512
%define WS_MAX_SLOTS        8

%define PROP_KEY_PTR    0       ; qword
%define PROP_KEY_LEN    8       ; qword
%define PROP_VAL        16      ; JsVal (24 bytes)
%define PROP_SIZE       40

%define HOBJ_PROP_COUNT 0       ; dword (total properties: 0..unlimited)
%define HOBJ_FLAGS      4       ; dword
%define HOBJ_EXTRA      8       ; qword (resp body_ptr / proxy target_id)
%define HOBJ_EXTRA2     16      ; qword (resp body_len / proxy handler_id)
%define HOBJ_PROPS_PTR  24      ; qword (points to inline HOBJ_INLINE initially, or grown arena Prop* array)
%define HOBJ_PROP_CAP   32      ; dword (16 initially, doubles 32->64->128->256->... up to 16384)
%define HOBJ_NODE_REF   36      ; dword (1-indexed DOM node_idx if this HOBJ is a node expando, else 0)
%define HOBJ_INLINE     40      ; 16 * 40 = 640 bytes -> 680 -> pad to 688
%define HOBJ_SIZE       688
%define HOBJ_INIT_CAP   16
%define HOBJ_MAX_CAP    16384
%define VM_MAX_OBJS     1048576

; Heap Array JsHeapArr (32 bytes, max 65536)
%define HARR_LEN        0       ; dword
%define HARR_CAP        4       ; dword
%define HARR_DATA       8       ; qword (JsVal* array)
%define HARR_FLAGS      16      ; dword (bit0=active, bit1=mmap_backed, bit2=frozen)
%define HARR_ALLOC_SZ   20      ; dword
%define HARR_RAW_ID     24      ; dword (-1 if none, else raw array id for tagged templates)
%define HARR_EXP_OBJ    28      ; dword (-1 if none, else lazy HOBJ expando for own array properties)
%define HARR_SIZE       32
%define VM_ARRS_INIT_CAP 65536
%define VM_ARRS_HARD_CAP 4194304 ; 4M arrays = 128 MB virtual max

; JsVm Struct (17,174,528 bytes demand-paged) + separate 8 MB arena
%define VM_DOC          0
%define VM_SRC          8
%define VM_SRC_LEN      16
%define VM_POS          24
%define VM_STEPS        32
%define VM_ERROR        36      ; 0=ok, 1=runtime/parse err, 2=JS throw
%define VM_RETURNING    40      ; 1 if returning from fn
%define VM_CALL_DEPTH   44
%define VM_SKIPPING     48
%define VM_VAR_COUNT    52
%define VM_FN_COUNT     56
%define VM_LST_COUNT    60
%define VM_ARENA_USED   64      ; dword
%define VM_TOK_KIND     68
%define VM_TOK_PTR      72
%define VM_TOK_LEN      80
%define VM_TOK_INT      88      ; int64 OR double bits for TOK_FLOAT
%define VM_RET_VAL      96      ; 24 bytes
%define VM_LAST_VAL     120     ; 24 bytes
%define VM_LAST_LV      144     ; 24 bytes
%define VM_ERR_MSG      168     ; 64 bytes
%define VM_ERR_LEN      232     ; dword
%define VM_JIT_USED     236     ; dword
%define VM_ARENA_PTR    240     ; qword (8 MB demand-paged arena)
%define VM_OBJ_COUNT    248     ; dword
%define VM_ARR_COUNT    252     ; dword
%define VM_SCOPE_DEPTH  256     ; dword
%define VM_BREAK_FLAG   260     ; dword (0=none, 1=break, 2=continue)
%define VM_RAF_FN       264     ; dword (-1 if none)
%define VM_KEY_LST_CNT  268     ; dword
%define VM_ENV_COUNT    272     ; dword
%define VM_MMAP_COUNT   276     ; dword
%define VM_WASM_COUNT   280     ; dword
%define VM_KEY_EV_OBJ   284     ; dword (-1 until allocated)
%define VM_THROW_VAL    288     ; 24 bytes (JsVal)
%define VM_THIS_VAL     312     ; 24 bytes (current 'this' JsVal)
%define VM_CUR_CTOR     336     ; dword (active class HOBJ id for super())
%define VM_IN_NEW       340     ; dword (1 while parsing 'new Ctor(...)')
%define VM_MT_HEAD      344     ; dword (microtask queue head)
%define VM_MT_TAIL      348     ; dword (microtask queue tail)
%define VM_OBS_CNT      352     ; dword (MutationObserver count, max 32)
%define VM_SHADOW_CNT   356     ; dword (ShadowRoot binding count, max 64)
%define VM_CAN_REGEX    360     ; dword (1 if '/' starts regex literal)
; Phase 6 VM Header Fields (364..511)
%define VM_CUR_SCOPE    364     ; dword (active JsScope id, 0=global)
%define VM_SCOPE_COUNT  368     ; dword
%define VM_WINDOW_OBJ   372     ; dword (real global window HOBJ id)
%define VM_PROTO_OBJ    376     ; dword
%define VM_PROTO_ARR    380     ; dword
%define VM_PROTO_STR    384     ; dword
%define VM_PROTO_FN     388     ; dword
%define VM_PROTO_NUM    392     ; dword
%define VM_PROTO_ERR    396     ; dword
%define VM_PROTO_EVT    400     ; dword
%define VM_PROTO_NODE   404     ; dword
%define VM_SYM_COUNT    408     ; dword
%define VM_EV_LST_COUNT 412     ; dword
%define VM_EXPANDO_CNT  416     ; dword
%define VM_BREAK_LBL_P  424     ; qword
%define VM_BREAK_LBL_L  432     ; qword
%define VM_CUR_LBL_P    440     ; qword
%define VM_CUR_LBL_L    448     ; qword
%define VM_NEXT_TMR_ID  460     ; dword
%define VM_DOC_OBJ      464     ; dword
%define VM_HISTORY_IDX  468     ; dword
%define VM_READY_STATE  472     ; dword (0="loading", 1="interactive", 2="complete")
%define VM_ASYNC_CTX    476     ; dword (active async activation HOBJ id, -1 if none)
%define VM_ASYNC_SUSP   480     ; dword (1 while unwinding a suspended async call, 0 otherwise)
%define VM_ASYNC_STEP   484     ; dword (index of current await point within this async call)
%define VM_ASYNC_RESUME 488     ; dword (ctx HOBJ id being resumed by vm_async_resume, -1 if none)
%define VM_NEW_TARGET   492     ; dword (outermost class HOBJ id for ES6 new.target, -1 if none)
%define VM_ARRS_PTR     496     ; qword (growable mmap JsHeapArr descriptor table)
%define VM_ARRS_CAP     504     ; dword (current allocated JsHeapArr capacity)
; Scaled Demand-Paged Tables (exact match with es_std.asm! 0 KB RSS until touched!)
%define VM_VARS_OFF     512      ; 8192 * 64 = 524288 -> 524800
; (524800..101188096 reserved gap; VM_FUNCS_OFF scaled to 1M entries at 538099456)
%define VM_LSTS_OFF     101188096 ; 64 * 8 = 512 -> 101188608
%define VM_KEY_LSTS_OFF 101188608 ; 16 * 8 = 128 -> 101188736
%define VM_TIMERS_OFF   101188736 ; 512 * 32 = 16384 -> 101205120
%define VM_MMAPS_OFF    101205120 ; 1024 * 16 = 16384 -> 101221504
%define VM_WASMS_OFF    101221504 ; 16 * 8 = 128 -> 101221632
; (101221632..109610240 reserved gap; array descriptors live in growable VM_ARRS_PTR)
%define VM_MT_OFF       109610240 ; 4096 * 64 = 262144 -> 109872384
%define VM_MT_CAP       4096
%define MT_FN_IDX       0       ; dword
%define MT_PROMISE_ID   4       ; dword (-1 if none)
%define MT_ARG          8       ; 24 bytes (JsVal)
%define MT_IS_CATCH     32      ; dword
%define MT_SIZE         64
%define VM_OBS_OFF      109872384 ; 32 * 16 = 512 -> 109872896
%define VM_OBS_CAP      32
%define OBS_ACTIVE      0       ; dword
%define OBS_TARGET      4       ; dword (node_idx)
%define OBS_CB_FN       8       ; dword (fn_idx)
%define OBS_OBJ_ID      12      ; dword (observer HOBJ id)
%define OBS_SIZE        16
%define VM_SHADOW_OFF   109872896 ; 1024 * 8 = 8192 -> 109881088
%define VM_SHADOW_CAP   1024
%define SHD_HOST        0       ; dword
%define SHD_ROOT        4       ; dword
%define SHD_SIZE        8
%define VM_EV_LSTS_OFF  109881088 ; 4096 * 32 = 131072 -> 110012160
%define VM_EXPANDOS_OFF 110012160 ; 32768 * 8 = 262144 -> 110274304
%define VM_MAX_EXPANDOS 32768
%define VM_SYMS_OFF     110274304 ; 256 * 24 = 6144 -> 110280448
%define VM_OBJS_OFF     110280448 ; 1048576 * 688 = 721420288 -> 831700736
%define VM_SCOPES_OFF   831700736 ; 2097152 * 32 = 67108864 -> 898809600
%define VM_FUNCS_OFF    898809600 ; 1048576 * 384 = 402653184 -> 1301462784
%define VM_TOTAL_SIZE   1301463040 ; 1301462784 rounded up to 4096
%define VM_ARENA_CAP    2147418112 ; ~2 GB demand-paged arena (0 KB RSS until touched!)
%define VM_MAX_STEPS    12000000
%define VM_MAX_DEPTH    1024

; Token Kinds
%define TOK_EOF         0
%define TOK_INT         1
%define TOK_STR         2
%define TOK_IDENT       3
%define TOK_LPAREN      4
%define TOK_RPAREN      5
%define TOK_LBRACE      6
%define TOK_RBRACE      7
%define TOK_SEMI        8
%define TOK_COMMA       9
%define TOK_DOT         10
%define TOK_QMARK       11
%define TOK_COLON       12
%define TOK_PLUS        13
%define TOK_MINUS       14
%define TOK_STAR        15
%define TOK_SLASH       16
%define TOK_PERCENT     17
%define TOK_BANG        18
%define TOK_ASSIGN      19
%define TOK_PLUSEQ      20
%define TOK_MINUSEQ     21
%define TOK_STAREQ      22
%define TOK_SLASHEQ     23
%define TOK_PLUSPLUS    24
%define TOK_MINUSMINUS  25
%define TOK_EQ          26
%define TOK_NEQ         27
%define TOK_LT          28
%define TOK_LE          29
%define TOK_GT          30
%define TOK_GE          31
%define TOK_AND         32
%define TOK_OR          33
%define TOK_FLOAT       34
%define TOK_LBRACK      35
%define TOK_RBRACK      36
%define TOK_BITAND      37
%define TOK_BITOR       38
%define TOK_BITXOR      39
%define TOK_BITNOT      40
%define TOK_SHL         41
%define TOK_SAR         42
%define TOK_SHR         43
%define TOK_ARROW       44
%define TOK_REGEX       45
%define TOK_SEQ         46      ; ===
%define TOK_SNEQ        47      ; !==
%define TOK_DOTDOTDOT   48      ; ...
%define TOK_QDOT        49      ; ?.
%define TOK_QQ          80      ; ??
%define TOK_POW         81      ; **
%define TOK_POWEQ       82      ; **=
%define TOK_MODEQ       83      ; %=
%define TOK_ANDEQ       84      ; &=
%define TOK_OREQ        85      ; |=
%define TOK_XOREQ       86      ; ^=
%define TOK_SHLEQ       87      ; <<=
%define TOK_SAREQ       88      ; >>=
%define TOK_SHREQ       89      ; >>>=
%define TOK_LAND_EQ     90      ; &&=
%define TOK_LOR_EQ      91      ; ||=
%define TOK_QQ_EQ       92      ; ??=
%define TOK_BIGINT      93      ; 123n
%define TOK_TMPL        94      ; `...${...}...`

%define KW_LET          50
%define KW_VAR          51
%define KW_CONST        52
%define KW_IF           53
%define KW_ELSE         54
%define KW_WHILE        55
%define KW_FOR          56
%define KW_FUNCTION     57
%define KW_RETURN       58
%define KW_TRUE         59
%define KW_FALSE        60
%define KW_NULL         61
%define KW_UNDEFINED    62
%define KW_TYPEOF       63
%define KW_TRY          64
%define KW_CATCH        65
%define KW_FINALLY      66
%define KW_THROW        67
%define KW_NEW          68
%define KW_BREAK        69
%define KW_CONTINUE     70
%define KW_UNSUP        71
%define KW_CLASS        72
%define KW_EXTENDS      73
%define KW_THIS         74
%define KW_SUPER        75
%define KW_ASYNC        76
%define KW_AWAIT        77
%define KW_DO           100
%define KW_SWITCH       101
%define KW_CASE         102
%define KW_DEFAULT      103
%define KW_IN           104
%define KW_INSTANCEOF   105
%define KW_DELETE       106
%define KW_VOID         107
%define TOK_BAD         99

section .rodata

align 8
f64_pi:             dq 0x400921FB54442D18       ; 3.14159265358979323846
f64_ten:            dq 0x4024000000000000       ; 10.0
f64_one:            dq 0x3FF0000000000000       ; 1.0
f64_half:           dq 0x3FE0000000000000       ; 0.5
f64_1e6:            dq 0x412E848000000000       ; 1000000.0
f64_1e15:           dq 0x430C6BF526340000       ; 1e15
align 16
f64_abs_mask:       dq 0x7FFFFFFFFFFFFFFF, 0
align 16
f64_sign_mask:      dq 0x8000000000000000, 0

; Keywords
s_kw_let:           db "let", 0
s_kw_var:           db "var", 0
s_kw_const:         db "const", 0
s_kw_if:            db "if", 0
s_kw_else:          db "else", 0
s_kw_while:         db "while", 0
s_kw_for:           db "for", 0
s_kw_function:      db "function", 0
s_kw_return:        db "return", 0
s_kw_true:          db "true", 0
s_kw_false:         db "false", 0
s_kw_null:          db "null", 0
s_kw_undefined:     db "undefined", 0
s_kw_typeof:        db "typeof", 0
s_kw_try:           db "try", 0
s_kw_catch:         db "catch", 0
s_kw_finally:       db "finally", 0
s_kw_throw:         db "throw", 0
s_kw_new:           db "new", 0
s_kw_break:         db "break", 0
s_kw_continue:      db "continue", 0
s_kw_class:         db "class", 0
s_kw_extends:       db "extends", 0
s_kw_this:          db "this", 0
s_kw_super:         db "super", 0
s_kw_import:        db "import", 0
s_kw_export:        db "export", 0
s_kw_async:         db "async", 0
s_kw_await:         db "await", 0
s_kw_switch:        db "switch", 0
s_kw_do:            db "do", 0
s_kw_case:          db "case", 0
s_kw_default:       db "default", 0
s_kw_in:            db "in", 0
s_kw_instanceof:    db "instanceof", 0
s_kw_delete:        db "delete", 0
s_kw_void:          db "void", 0
s_module_type:      db "module", 0
s_arguments:        db "arguments", 0
s_of_ctx:           db "of", 0
s_typeof_sym:       db "symbol", 0
s_typeof_bigint:    db "bigint", 0
s_sym_pfx:          db "Symbol(", 0
s_NaN_kw:           db "NaN", 0
s_Infinity_kw:      db "Infinity", 0
s_apply_k:          db "apply", 0
s_deleteProp_k:     db "deleteProperty", 0
s_bubbles_k:        db "bubbles", 0
s_cancelable_k:     db "cancelable", 0
s_removeEvLst_k:    db "removeEventListener", 0
s_dispatchEvent_k:  db "dispatchEvent", 0
s_get_k:            db "get", 0
s_set_k:            db "set", 0

align 8
kw_table:
    dq s_kw_let
    dd 3, KW_LET
    dq s_kw_var
    dd 3, KW_VAR
    dq s_kw_const
    dd 5, KW_CONST
    dq s_kw_if
    dd 2, KW_IF
    dq s_kw_else
    dd 4, KW_ELSE
    dq s_kw_while
    dd 5, KW_WHILE
    dq s_kw_for
    dd 3, KW_FOR
    dq s_kw_function
    dd 8, KW_FUNCTION
    dq s_kw_return
    dd 6, KW_RETURN
    dq s_kw_true
    dd 4, KW_TRUE
    dq s_kw_false
    dd 5, KW_FALSE
    dq s_kw_null
    dd 4, KW_NULL
    dq s_kw_undefined
    dd 9, KW_UNDEFINED
    dq s_kw_typeof
    dd 6, KW_TYPEOF
    dq s_kw_try
    dd 3, KW_TRY
    dq s_kw_catch
    dd 5, KW_CATCH
    dq s_kw_finally
    dd 7, KW_FINALLY
    dq s_kw_throw
    dd 5, KW_THROW
    dq s_kw_new
    dd 3, KW_NEW
    dq s_kw_break
    dd 5, KW_BREAK
    dq s_kw_continue
    dd 8, KW_CONTINUE
    dq s_kw_class
    dd 5, KW_CLASS
    dq s_kw_extends
    dd 7, KW_EXTENDS
    dq s_kw_this
    dd 4, KW_THIS
    dq s_kw_super
    dd 5, KW_SUPER
    dq s_kw_import
    dd 6, KW_UNSUP
    dq s_kw_export
    dd 6, KW_UNSUP
    dq s_kw_async
    dd 5, KW_ASYNC
    dq s_kw_await
    dd 5, KW_AWAIT
    dq s_kw_switch
    dd 6, KW_SWITCH
    dq s_kw_do
    dd 2, KW_DO
    dq s_kw_case
    dd 4, KW_CASE
    dq s_kw_default
    dd 7, KW_DEFAULT
    dq s_kw_in
    dd 2, KW_IN
    dq s_kw_instanceof
    dd 10, KW_INSTANCEOF
    dq s_kw_delete
    dd 6, KW_DELETE
    dq s_kw_void
    dd 4, KW_VOID
%define KW_COUNT 37

; Built-in globals & namespaces
s_document:         db "document", 0
s_window:           db "window", 0
s_console:          db "console", 0
s_Math:             db "Math", 0
s_JSON:             db "JSON", 0
s_WebAssembly:      db "WebAssembly", 0
s_fetch:            db "fetch", 0
s_setTimeout:       db "setTimeout", 0
s_raf:              db "requestAnimationFrame", 0
s_parseInt:         db "parseInt", 0
s_parseFloat:       db "parseFloat", 0
s_Uint8Array:       db "Uint8Array", 0
s_jit_bench_fn:     db "assembliumJitBench", 0

; Properties & methods
s_log:              db "log", 0
s_title:            db "title", 0
s_body:             db "body", 0
s_getElementById:   db "getElementById", 0
s_querySelector:    db "querySelector", 0
s_querySelectorAll: db "querySelectorAll", 0
s_createElement:    db "createElement", 0
s_appendChild:      db "appendChild", 0
s_removeChild:      db "removeChild", 0
s_classList:        db "classList", 0
s_add:              db "add", 0
s_remove:           db "remove", 0
s_toggle:           db "toggle", 0
s_contains:         db "contains", 0
s_textContent:      db "textContent", 0
s_innerHTML:        db "innerHTML", 0
s_value:            db "value", 0
s_style:            db "style", 0
s_id:               db "id", 0
s_className:        db "className", 0
s_class:            db "class", 0
s_setAttribute:     db "setAttribute", 0
s_getAttribute:     db "getAttribute", 0
s_addEventListener: db "addEventListener", 0
s_click:            db "click", 0
s_keydown:          db "keydown", 0
s_keyup:            db "keyup", 0
s_onclick:          db "onclick", 0
s_src:              db "src", 0
s_type:             db "type", 0
s_text_js:          db "text/javascript", 0
s_app_js:           db "application/javascript", 0
s_length:           db "length", 0
s_push:             db "push", 0
s_pop:              db "pop", 0
s_join:             db "join", 0
s_slice:            db "slice", 0
s_indexOf:          db "indexOf", 0
s_split:            db "split", 0
s_toUpperCase:      db "toUpperCase", 0
s_toLowerCase:      db "toLowerCase", 0
s_trim:             db "trim", 0
s_charCodeAt:       db "charCodeAt", 0
s_charAt:           db "charAt", 0
s_subarray:         db "subarray", 0
s_PI:               db "PI", 0
s_sin:              db "sin", 0
s_cos:              db "cos", 0
s_sqrt:             db "sqrt", 0
s_floor:            db "floor", 0
s_ceil:             db "ceil", 0
s_round:            db "round", 0
s_abs:              db "abs", 0
s_min:              db "min", 0
s_max:              db "max", 0
s_imul:             db "imul", 0
s_parse:            db "parse", 0
s_stringify:        db "stringify", 0
s_then:             db "then", 0
s_ok:               db "ok", 0
s_status:           db "status", 0
s_text:             db "text", 0
s_json:             db "json", 0
s_arrayBuffer:      db "arrayBuffer", 0
s_clone:            db "clone", 0
s_pv_key:           db "__v", 0
s_getContext:       db "getContext", 0
s_fillStyle:        db "fillStyle", 0
s_fillRect:         db "fillRect", 0
s_clearRect:        db "clearRect", 0
s_fillText:         db "fillText", 0
s_createImageData:  db "createImageData", 0
s_putImageData:     db "putImageData", 0
s_putMemoryImage:   db "putMemoryImage", 0
s_width:            db "width", 0
s_height:           db "height", 0
s_data:             db "data", 0
s_instantiate:      db "instantiate", 0
s_instance:         db "instance", 0
s_exports:          db "exports", 0
s_memory:           db "memory", 0
s_memorySlice:      db "memorySlice", 0
s_key:              db "key", 0
s_keyCode:          db "keyCode", 0

; Key name strings for js_dispatch_key
s_k_up:             db "ArrowUp", 0
s_k_down:           db "ArrowDown", 0
s_k_left:           db "ArrowLeft", 0
s_k_right:          db "ArrowRight", 0
s_k_enter:          db "Enter", 0
s_k_esc:            db "Escape", 0
s_k_bs:             db "Backspace", 0
s_k_tab:            db "Tab", 0

; Style property JS -> CSS names
s_js_color:         db "color", 0
s_js_bgColor:       db "backgroundColor", 0
s_css_bgColor:      db "background-color", 0
s_js_display:       db "display", 0
s_js_fontWeight:    db "fontWeight", 0
s_css_fontWeight:   db "font-weight", 0
s_js_fontStyle:     db "fontStyle", 0
s_css_fontStyle:    db "font-style", 0
s_js_textAlign:     db "textAlign", 0
s_css_textAlign:    db "text-align", 0
s_js_textDec:       db "textDecoration", 0
s_css_textDec:      db "text-decoration", 0

; Display strings
s_disp_none:        db "none", 0
s_disp_block:       db "block", 0
s_disp_inline:      db "inline", 0
s_disp_ib:          db "inline-block", 0
s_disp_flex:        db "flex", 0

; JIT benchmark output fragments
s_jb_1:             db "Interp: "
s_jb_2:             db " us | x86-64 JIT: "
s_jb_3:             db " us ("
s_jb_4:             db "x speedup, result="

; Stringification literals
s_elem_str:         db "[Element]", 0
s_fn_str:           db "[Function]", 0
s_obj_str:          db "[Object]", 0
s_nan_str:          db "NaN", 0
s_inf_str:          db "Infinity", 0
s_typeof_num:       db "number", 0
s_typeof_str:       db "string", 0
s_typeof_bool:      db "boolean", 0
s_typeof_obj:       db "object", 0
s_typeof_fn:        db "function", 0
s_typeof_undef:     db "undefined", 0
s_comma:            db ",", 0
s_sp:               db " "
s_nl:               db 10

; Error messages
err_syntax:         db "SyntaxError: unsupported expression", 0
err_unexpected:     db "SyntaxError: unexpected token", 0
err_steps:          db "RuntimeError: step limit exceeded", 0
err_depth:          db "RuntimeError: stack overflow", 0
err_lval:           db "SyntaxError: invalid assignment target", 0
err_oom:            db "RuntimeError: out of memory", 0
err_json:           db "SyntaxError: invalid JSON", 0
err_wasm:           db "RuntimeError: WebAssembly instantiate failed", 0

; Phase 4 Web APIs: localStorage, cookie, WebSocket, WebGL, Web Audio
align 8
f64_255:            dq 0x406FE00000000000       ; 255.0
f64_440:            dq 0x407B800000000000       ; 440.0

s_localStorage:     db "localStorage", 0
s_getItem:          db "getItem", 0
s_setItem:          db "setItem", 0
s_removeItem:       db "removeItem", 0
s_clear:            db "clear", 0
s_cookie:           db "cookie", 0
s_localhost:        db "localhost", 0

s_WebSocket:        db "WebSocket", 0
s_readyState:       db "readyState", 0
s_onmessage:        db "onmessage", 0
s_onopen:           db "onopen", 0
s_onclose:          db "onclose", 0
s_send:             db "send", 0
s_close:            db "close", 0
s_poll:             db "poll", 0
s_ws_hdr1:          db "GET "
s_ws_hdr2:          db " HTTP/1.1", 13, 10, "Host: "
s_ws_hdr3:          db 13, 10, "Upgrade: websocket", 13, 10, "Connection: Upgrade", 13, 10, "Sec-WebSocket-Key: "
s_ws_hdr4:          db 13, 10, "Sec-WebSocket-Version: 13", 13, 10, 13, 10
s_ws_101:           db " 101 ", 0

s_webgl:            db "webgl", 0
s_exp_webgl:        db "experimental-webgl", 0
s_clearColor:       db "clearColor", 0
s_viewport:         db "viewport", 0
s_enable:           db "enable", 0
s_setMVP:           db "setMVP", 0
s_setLight:         db "setLight", 0
s_setWireframe:     db "setWireframe", 0
s_drawTriangles:    db "drawTriangles", 0
s_drawTorus:        db "drawTorus", 0
s_drawIcosahedron:  db "drawIcosahedron", 0
s_drawCube:         db "drawCube", 0
s_drawPreset:       db "drawPreset", 0
s_COLOR_BUF_BIT:    db "COLOR_BUFFER_BIT", 0
s_DEPTH_BUF_BIT:    db "DEPTH_BUFFER_BIT", 0
s_DEPTH_TEST:       db "DEPTH_TEST", 0
s_TRIANGLES:        db "TRIANGLES", 0

s_AudioContext:     db "AudioContext", 0
s_OfflineAudioCtx:  db "OfflineAudioContext", 0
s_createOsc:        db "createOscillator", 0
s_createGain:       db "createGain", 0
s_getWaveform:      db "getWaveform", 0
s_reset:            db "reset", 0
s_destination:      db "destination", 0
s_sampleRate:       db "sampleRate", 0
s_currentTime:      db "currentTime", 0
s_frequency:        db "frequency", 0
s_gain:             db "gain", 0
s_connect:          db "connect", 0
s_start:            db "start", 0
s_stop:             db "stop", 0
s_sine:             db "sine", 0
s_square:           db "square", 0
s_sawtooth:         db "sawtooth", 0
s_triangle:         db "triangle", 0

; Phase 5 SPA / ES6 / Web API Strings
s_Promise:          db "Promise", 0
s_Map:              db "Map", 0
s_Set:              db "Set", 0
s_ArrayBuffer:      db "ArrayBuffer", 0
s_Int32Array:       db "Int32Array", 0
s_Float32Array:     db "Float32Array", 0
s_Float64Array:     db "Float64Array", 0
s_webgpu:           db "webgpu", 0
s_RegExp:           db "RegExp", 0
s_URL:              db "URL", 0
s_URLSearchParams:  db "URLSearchParams", 0
s_FormData:         db "FormData", 0
s_MutationObserver: db "MutationObserver", 0
s_Object:           db "Object", 0
s_Array:            db "Array", 0

s_dunder_proto:     db "__proto__", 0
s_prototype:        db "prototype", 0
s_constructor:      db "constructor", 0
s_dunder_ctor:      db "__ctor__", 0
s_dunder_super:     db "__super__", 0
s_ptgt_vm:          db "__ptgt__", 0
s_sym_iter_vm:      db "Symbol(Symbol.iterator)", 0
s_next_vm:          db "next", 0
s_done_vm:          db "done", 0
s_value_vm:         db "value", 0
s_dunder_err:       db "__err", 0
s_dunder_on_ok:     db "__on_ok", 0
s_dunder_on_err:    db "__on_err", 0
s_dunder_next_p:    db "__next_p", 0

s_resolve:          db "resolve", 0
s_reject:           db "reject", 0
s_catch:            db "catch", 0
s_finally:          db "finally", 0
s_dunder_rx:        db "_rx", 0
s_dunder_acb:       db "_acb", 0
s_async_t:          db "_t", 0
s_async_err:        db "_err", 0
s_gen_sub:          db "_sub", 0
s_gen_y:            db "_y", 0
s_throw_vm:         db "throw", 0
s_rx_ok:            db "ok", 0
s_rx_er:            db "er", 0
s_set:              db "set", 0
s_get:              db "get", 0
s_has:              db "has", 0
s_delete:           db "delete", 0
s_size:             db "size", 0
s_byteLength:       db "byteLength", 0
s_test:             db "test", 0
s_exec:             db "exec", 0
s_match:            db "match", 0
s_replace:          db "replace", 0
s_source:           db "source", 0
s_flags:            db "flags", 0
s_lastIndex:        db "lastIndex", 0
s_index:            db "index", 0
s_input:            db "input", 0
s_global:           db "global", 0
s_ignoreCase:       db "ignoreCase", 0
s_multiline:        db "multiline", 0
s_sticky:           db "sticky", 0
s_protocol:         db "protocol", 0
s_hostname:         db "hostname", 0
s_pathname:         db "pathname", 0
s_search:           db "search", 0
s_searchParams:     db "searchParams", 0
s_href:             db "href", 0
s_toString:         db "toString", 0
s_valueOf_vm:       db "valueOf", 0
s_description_vm:   db "description", 0
s_prim_key_vm:      db "__prim__", 0
s_err_null_obj_vm:  db "Cannot convert undefined or null to object", 0
s_err_json_vm:      db "Invalid JSON", 0
s_date_iso_vm:      db "2026-01-01T00:00:00.000Z", 0
align 8
f64_nan_vm:         dq 0x7FF8000000000000
f64_inf_vm:         dq 0x7FF0000000000000
f64_ninf_vm:        dq 0xFFF0000000000000
f64_2p52_vm:        dq 0x4330000000000000
s_append:           db "append", 0
s_observe:          db "observe", 0
s_disconnect:       db "disconnect", 0
s_takeRecords:      db "takeRecords", 0
s_attachShadow:     db "attachShadow", 0
s_shadowRoot:       db "shadowRoot", 0
s_mode:             db "mode", 0
s_closed:           db "closed", 0
s_method:           db "method", 0
s_POST:             db "POST", 0
s_target:           db "target", 0
s_childList:        db "childList", 0
s_attributes:       db "attributes", 0
s_characterData:    db "characterData", 0
s_map:              db "map", 0
s_filter:           db "filter", 0
s_forEach:          db "forEach", 0
s_keys:             db "keys", 0
s_assign:           db "assign", 0
s_create:           db "create", 0
s_isArray:          db "isArray", 0
s_slash_root:       db "/", 0
s_empty_str:        db "", 0
s_tr_ext:           db "[JS] ext ", 0
s_tr_inl:           db "[JS] inl#", 0
s_tr_fail:          db " FETCH_FAIL", 10, 0
s_tr_ok:            db " -> OK", 10, 0
s_tr_err:           db " -> ERR=", 0
s_tr_pos:           db " pos=", 0
s_tr_tok:           db " tok=", 0
s_tr_msg:           db " msg=", 0
s_tr_near:          db " near=[", 0
s_tr_sum:           db "[JS] SUMMARY nodes=", 0
s_tr_objs:          db " objs=", 0
s_tr_arrs:          db " arrs=", 0
s_tr_fns:           db " fns=", 0
s_tr_arena:         db " arena=", 0
s_domcontentloaded: db "DOMContentLoaded", 0
s_readystatechange: db "readystatechange", 0
s_ev_load:          db "load", 0
s_ev_error:         db "error", 0
s_onload_k:         db "onload", 0
s_onerror_k:        db "onerror", 0

section .bss
alignb 16
g_local_storage:    resb LS_MAX_ENTRIES * LS_ENTRY_SIZE
g_ws_slots:         resb WS_MAX_SLOTS * WS_SLOT_SIZE
g_webgl_clear_col:  resd MAX_CANVASES
g_script_ran_bits:  resb (DOM_MAX_NODES / 8)
g_vm_strict:        resd 1
g_builtin_obj_expando: resd 128
g_last_cat_ptr:     resq 1
g_last_cat_len:     resq 1
g_last_cat_cap:     resq 1
global g_js_trace, g_js_timed_out
g_js_trace:         resd 1
g_js_drain_deadline: resq 1
g_js_timed_out:     resd 1
g_js_dl_ticks:      resd 1
g_kebab_buf:        resb 128

section .data
global g_js_jit_enabled, g_js_jit_used
g_js_jit_enabled:   dd 1
g_js_jit_used:      dd 0

section .text

global js_vm_init, js_vm_free, js_run_scripts, js_eval, js_trigger_click
global js_vm_get_fn_info, js_vm_get_jit_used
global js_has_raf, js_tick_timers, js_dispatch_key
; Exports for src/js/es_std.asm & src/js/modules.asm
global vm_arena_alloc, vm_arena_strdup, vm_set_error
global val_copy, val_set_null, val_set_js_null, val_is_truthy
global val_to_int, val_to_f64, val_to_str, vm_val_eq, vm_val_strict_eq
global vm_hobj_new, vm_hobj_get, vm_hobj_set, vm_hobj_define, vm_hobj_delete, vm_hobj_has_own, vm_hobj_get_raw, vm_is_internal_key
global vm_harr_new, vm_harr_push, vm_harr_pop, vm_harr_get, vm_harr_set, vm_harr_join
global vm_decl_var, vm_set_var, vm_find_var
global vm_promise_wrap, vm_promise_make_rejected, vm_promise_settle, vm_promise_then_catch
global vm_enqueue_mt, vm_drain_microtasks
global js_call_fn, js_call_val, vm_get_fn_obj, vm_get_node_expando, vm_get_builtin_expando, vm_attach_shadow
global json_parse_str, json_stringify_val, vm_notify_mutation, map_js_style_prop, vm_dom_style_update
global vm_exec_arr, vm_exec_str
global vm_exec_map_method, vm_exec_set_method, vm_exec_regexp_method, vm_exec_promise_ns, vm_gen_step, vm_exec_classlist

; ============================================================================
; js_vm_init(rdi=doc_ptr) -> rax = 0 ok, -1 err
; Demand-paged anonymous mmap (kernel zero-initialized; no full memset!).
; ============================================================================
js_vm_init:
    push rbx
    push r12
    mov rbx, rdi
    cmp qword [rbx + DOC_JS_VM_PTR], 0
    jne .already
    mov rdi, VM_TOTAL_SIZE
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov r12, rax
    mov rdi, VM_ARENA_CAP
    call mem_alloc_pages
    test rax, rax
    jz .fail_vm
    mov [r12 + VM_ARENA_PTR], rax
    mov rdi, VM_ARRS_INIT_CAP * HARR_SIZE
    call mem_alloc_pages
    test rax, rax
    jz .fail_arena
    mov [r12 + VM_ARRS_PTR], rax
    mov dword [r12 + VM_ARRS_CAP], VM_ARRS_INIT_CAP
    mov [r12 + VM_DOC], rbx
    mov dword [r12 + VM_RAF_FN], -1
    mov dword [r12 + VM_KEY_EV_OBJ], -1
    mov dword [r12 + VM_CUR_CTOR], -1
    mov dword [r12 + VM_CAN_REGEX], 1
    mov dword [r12 + VM_ASYNC_CTX], -1
    mov dword [r12 + VM_ASYNC_SUSP], 0
    mov dword [r12 + VM_ASYNC_STEP], 0
    mov dword [r12 + VM_ASYNC_RESUME], -1
    mov dword [r12 + VM_NEW_TARGET], -1
    mov qword [rel g_last_cat_ptr], 0
    ; Initialize global lexical scope 0
    mov dword [r12 + VM_CUR_SCOPE], 0
    mov dword [r12 + VM_SCOPE_COUNT], 1
    mov dword [r12 + VM_SCOPES_OFF + SCP_PARENT], -1
    mov dword [r12 + VM_SCOPES_OFF + SCP_COUNT], 0
    mov dword [r12 + VM_SCOPES_OFF + SCP_CAP], 64
    mov dword [r12 + VM_SCOPES_OFF + SCP_FLAGS], 3
    mov rdi, r12
    mov rsi, 64 * VAR_SIZE
    call vm_arena_alloc
    mov [r12 + VM_SCOPES_OFF + SCP_VARS_PTR], rax
    mov [rbx + DOC_JS_VM_PTR], r12
    ; Reset built-in JVT_OBJ expando table to -1
    lea rdi, [rel g_builtin_obj_expando]
    mov ecx, 128
    mov eax, -1
    rep stosd
    mov qword [rel g_js_drain_deadline], 0
    mov dword [rel g_js_timed_out], 0
    ; Initialize ES2022+ stdlib, window HOBJ, prototypes & Symbols
    mov rdi, r12
    call es_init_vm
.already:
    xor eax, eax
    pop r12
    pop rbx
    ret
.fail_arena:
    mov rdi, [r12 + VM_ARENA_PTR]
    mov rsi, VM_ARENA_CAP
    call mem_free_pages
.fail_vm:
    mov rdi, r12
    mov rsi, VM_TOTAL_SIZE
    call mem_free_pages
.fail:
    mov rax, -1
    pop r12
    pop rbx
    ret

; ============================================================================
; js_vm_free(rdi=doc_ptr)
; ============================================================================
js_vm_free:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov rdi, rbx
    call js_module_reset
    mov r12, [rbx + DOC_JS_VM_PTR]
    test r12, r12
    jz .done

    ; Free JIT code pages
    mov rdi, r12
    call js_jit_free

    ; Close any WebSocket connections owned by this VM
    mov rdi, r12
    call vm_ws_close_all

    ; Free tracked WasmInstance* handles
    xor r13d, r13d
.wasm_l:
    cmp r13d, [r12 + VM_WASM_COUNT]
    jae .mmaps
    mov rdi, [r12 + VM_WASMS_OFF + r13 * 8]
    test rdi, rdi
    jz .wasm_n
    call wasm_free
.wasm_n:
    inc r13d
    jmp .wasm_l

.mmaps:
    xor r13d, r13d
.mm_l:
    cmp r13d, [r12 + VM_MMAP_COUNT]
    jae .free_arena
    shl r13, 4
    mov rdi, [r12 + VM_MMAPS_OFF + r13 + MMAP_PTR]
    mov rsi, [r12 + VM_MMAPS_OFF + r13 + MMAP_LEN]
    shr r13, 4
    test rdi, rdi
    jz .mm_n
    call mem_free_pages
.mm_n:
    inc r13d
    jmp .mm_l

.free_arena:
    mov rdi, [r12 + VM_ARRS_PTR]
    test rdi, rdi
    jz .free_arena_buf
    mov esi, [r12 + VM_ARRS_CAP]
    shl rsi, 5
    call mem_free_pages
.free_arena_buf:
    mov rdi, [r12 + VM_ARENA_PTR]
    test rdi, rdi
    jz .free_vm
    mov rsi, VM_ARENA_CAP
    call mem_free_pages
.free_vm:
    mov rdi, r12
    mov rsi, VM_TOTAL_SIZE
    call mem_free_pages
    mov qword [rbx + DOC_JS_VM_PTR], 0
.done:
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: vm_mmap_alloc(rdi=vm, rsi=size) -> rax = ptr or 0 (tracked for free)
; ============================================================================
vm_mmap_alloc:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    mov eax, [rbx + VM_MMAP_COUNT]
    cmp eax, VM_MAX_MMAPS
    jae .oom
    mov rdi, r12
    call mem_alloc_pages
    test rax, rax
    jz .oom
    mov ecx, [rbx + VM_MMAP_COUNT]
    inc dword [rbx + VM_MMAP_COUNT]
    shl rcx, 4
    mov [rbx + VM_MMAPS_OFF + rcx + MMAP_PTR], rax
    mov [rbx + VM_MMAPS_OFF + rcx + MMAP_LEN], r12
    pop r12
    pop rbx
    ret
.oom:
    mov rdi, rbx
    lea rsi, [rel err_oom]
    call vm_set_error
    xor eax, eax
    pop r12
    pop rbx
    ret

; ============================================================================
; js_vm_get_fn_info(rdi=vm_ptr, rsi=fn_idx, rdx=out_info_ptr) -> rax = 0 ok, -1 err
; Returns -1 for closure/arrow-expr functions so JIT safely falls back to VM.
; ============================================================================
js_vm_get_fn_info:
    test rdi, rdi
    jz .bad
    test rdx, rdx
    jz .bad
    test esi, esi
    js .bad
    cmp esi, [rdi + VM_FN_COUNT]
    jae .bad
    mov eax, esi
    imul rax, FN_SIZE
    lea rcx, [rdi + VM_FUNCS_OFF + rax]
    ; Skip JIT for closure-capturing, arrow-expr, bound, rest, param-src, or >8-param functions
    cmp dword [rcx + FN_ENV_ID], 0
    jge .bad
    cmp dword [rcx + FN_PARAM_COUNT], 8
    ja .bad
    test dword [rcx + FN_FLAGS], FN_FLAG_EXPR | FN_FLAG_REST | FN_FLAG_PSRC | FN_FLAG_BOUND | FN_FLAG_ARROW | FN_FLAG_GEN
    jnz .bad
    lea rax, [rcx + FN_NAME]
    mov [rdx], rax
    mov eax, [rcx + FN_NAME_LEN]
    mov [rdx + 8], eax
    mov eax, [rcx + FN_PARAM_COUNT]
    mov [rdx + 12], eax
    mov rax, [rcx + FN_BODY_PTR]
    mov [rdx + 16], rax
    mov rax, [rcx + FN_BODY_LEN]
    mov [rdx + 24], rax
    lea rax, [rcx + FN_PARAMS]
    mov [rdx + 32], rax
    xor eax, eax
    ret
.bad:
    mov rax, -1
    ret

; ============================================================================
; js_vm_get_jit_used(rdi=doc_ptr) -> rax = 1 if x86-64 JIT ran on doc, else 0
; ============================================================================
js_vm_get_jit_used:
    test rdi, rdi
    jz .global
    mov rax, [rdi + DOC_JS_VM_PTR]
    test rax, rax
    jz .zero
    mov eax, [rax + VM_JIT_USED]
    ret
.global:
    mov eax, [rel g_js_jit_used]
    ret
.zero:
    xor eax, eax
    ret

; ============================================================================
; Internal: vm_set_error(rdi=vm, rsi=cstr_msg)
; ============================================================================
vm_set_error:
    cmp dword [rdi + VM_ERROR], 0
    jne .done
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    mov dword [rbx + VM_ERROR], 1
    mov rdi, r12
    call str_len
    cmp rax, 63
    jbe .len_ok
    mov rax, 63
.len_ok:
    mov [rbx + VM_ERR_LEN], eax
    lea rdi, [rbx + VM_ERR_MSG]
    mov rsi, r12
    mov rdx, rax
    push rax
    call mem_copy
    pop rax
    mov byte [rbx + VM_ERR_MSG + rax], 0
    cmp dword [rel g_js_trace], 0
    je .no_tr
    mov rdi, rbx
    call vm_tr_result
.no_tr:
    pop r12
    pop rbx
.done:
    ret

; ============================================================================
; Internal: vm_arena_alloc(rdi=vm, rsi=size) -> rax = 8-byte aligned ptr (or 0)
; ============================================================================
vm_arena_alloc:
    mov eax, [rdi + VM_ARENA_USED]
    add eax, 7
    and eax, ~7
    mov rcx, rax
    add rcx, rsi
    cmp rcx, VM_ARENA_CAP
    ja .oom
    mov [rdi + VM_ARENA_USED], ecx
    add rax, [rdi + VM_ARENA_PTR]
    ret
.oom:
    lea rsi, [rel err_oom]
    call vm_set_error
    xor eax, eax
    ret

; ============================================================================
; Internal: vm_arena_strdup(rdi=vm, rsi=src, rdx=len) -> rax = ptr
; ============================================================================
vm_arena_strdup:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    lea rsi, [r13 + 1]
    call vm_arena_alloc
    test rax, rax
    jz .done
    push rax
    mov rdi, rax
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    pop rax
    mov byte [rax + r13], 0
.done:
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: vm_maybe_gc(rdi=vm)
; With 8 MB demand-paged arena & 4096-entry tables, GC stays non-destructive
; to shared lexical scopes while still reclaiming arena if truly needed.
; ============================================================================
vm_maybe_gc:
    ret

; ============================================================================
; Value Helpers
; ============================================================================
val_copy:
    mov rax, [rsi]
    mov [rdi], rax
    mov rax, [rsi + 8]
    mov [rdi + 8], rax
    mov rax, [rsi + 16]
    mov [rdi + 16], rax
    ret

val_set_null:
    mov qword [rdi], JVT_NULL
    mov qword [rdi + 8], 0
    mov qword [rdi + 16], 0
    ret

; val_set_js_null(rdi=val) -> sets JS `null` (distinct from `undefined` where VAL_DATA=0)
val_set_js_null:
    mov qword [rdi], JVT_NULL
    mov qword [rdi + 8], 1
    mov qword [rdi + 16], 0
    ret

; val_is_truthy(rdi=val) -> eax = 1/0
val_is_truthy:
    mov eax, [rdi + VAL_TYPE]
    cmp eax, JVT_NULL
    je .false
    cmp eax, JVT_INT
    je .chk_data
    cmp eax, JVT_BIGINT
    je .chk_data
    cmp eax, JVT_BOOL
    je .chk_data
    cmp eax, JVT_STR
    je .chk_len
    cmp eax, JVT_FLOAT
    je .chk_flt
    mov eax, 1
    ret
.chk_data:
    cmp qword [rdi + VAL_DATA], 0
    setne al
    movzx eax, al
    ret
.chk_len:
    cmp qword [rdi + VAL_LEN], 0
    setne al
    movzx eax, al
    ret
.chk_flt:
    movsd xmm0, [rdi + VAL_DATA]
    xorpd xmm1, xmm1
    ucomisd xmm0, xmm1
    jp .false
    jne .true
.false:
    xor eax, eax
    ret
.true:
    mov eax, 1
    ret

; str_to_f64(rdi=ptr, rsi=len, rdx=out_f64_ptr) -> rax = consumed bytes
; Parses optional whitespace, sign, integer, .fraction, e/E exponent.
str_to_f64:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi                ; ptr
    mov r12, rsi                ; len
    mov r13, rdx                ; out_f64_ptr
    xor r14, r14                ; pos
    xor ecx, ecx                ; neg = 0
    xorpd xmm0, xmm0            ; val = 0.0

.skip_ws:
    cmp r14, r12
    jae .done
    cmp byte [rbx + r14], ' '
    ja .chk_sign
    inc r14
    jmp .skip_ws

.chk_sign:
    cmp byte [rbx + r14], '-'
    jne .chk_plus
    mov ecx, 1
    inc r14
    jmp .int_part
.chk_plus:
    cmp byte [rbx + r14], '+'
    jne .int_part
    inc r14

.int_part:
    cmp r14, r12
    jae .apply_sign
    movzx eax, byte [rbx + r14]
    sub eax, '0'
    cmp eax, 9
    ja .chk_dot
    mulsd xmm0, [rel f64_ten]
    cvtsi2sd xmm1, eax
    addsd xmm0, xmm1
    inc r14
    jmp .int_part

.chk_dot:
    cmp r14, r12
    jae .apply_sign
    cmp byte [rbx + r14], '.'
    jne .chk_exp
    inc r14
    movsd xmm2, [rel f64_one]   ; scale = 1.0
.frac_loop:
    cmp r14, r12
    jae .chk_exp
    movzx eax, byte [rbx + r14]
    sub eax, '0'
    cmp eax, 9
    ja .chk_exp
    mulsd xmm2, [rel f64_ten]
    cvtsi2sd xmm1, eax
    divsd xmm1, xmm2
    addsd xmm0, xmm1
    inc r14
    jmp .frac_loop

.chk_exp:
    cmp r14, r12
    jae .apply_sign
    movzx eax, byte [rbx + r14]
    cmp al, 'e'
    je .do_exp
    cmp al, 'E'
    jne .apply_sign
.do_exp:
    inc r14
    xor edx, edx                ; exp_neg = 0
    cmp r14, r12
    jae .apply_sign
    cmp byte [rbx + r14], '-'
    jne .exp_plus
    mov edx, 1
    inc r14
    jmp .exp_digits
.exp_plus:
    cmp byte [rbx + r14], '+'
    jne .exp_digits
    inc r14
.exp_digits:
    xor r8d, r8d                ; exp_val
.ed_l:
    cmp r14, r12
    jae .exp_apply
    movzx eax, byte [rbx + r14]
    sub eax, '0'
    cmp eax, 9
    ja .exp_apply
    imul r8d, 10
    add r8d, eax
    inc r14
    jmp .ed_l
.exp_apply:
    cmp r8d, 308
    jbe .ea_l
    mov r8d, 308
.ea_l:
    test r8d, r8d
    jz .apply_sign
    test edx, edx
    jnz .ea_div
    mulsd xmm0, [rel f64_ten]
    jmp .ea_n
.ea_div:
    divsd xmm0, [rel f64_ten]
.ea_n:
    dec r8d
    jmp .ea_l

.apply_sign:
    test ecx, ecx
    jz .done
    xorpd xmm0, [rel f64_sign_mask]
.done:
    movsd [r13], xmm0
    mov rax, r14
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; val_to_int(rdi=val) -> rax = int64
val_to_int:
    mov eax, [rdi + VAL_TYPE]
    cmp eax, JVT_INT
    je .ret_data
    cmp eax, JVT_BIGINT
    je .ret_data
    cmp eax, JVT_BOOL
    je .ret_data
    cmp eax, JVT_FLOAT
    je .from_flt
    cmp eax, JVT_STR
    je .parse_str
    xor eax, eax
    ret
.ret_data:
    mov rax, [rdi + VAL_DATA]
    ret
.from_flt:
    cvttsd2si rax, qword [rdi + VAL_DATA]
    ret
.parse_str:
    sub rsp, 16
    mov rsi, [rdi + VAL_LEN]
    mov rdi, [rdi + VAL_DATA]
    mov rdx, rsp
    call dec_to_i64
    mov rax, [rsp]
    add rsp, 16
    ret

; val_to_f64(rdi=val) -> xmm0 = double
val_to_f64:
    mov eax, [rdi + VAL_TYPE]
    cmp eax, JVT_FLOAT
    je .ret_flt
    cmp eax, JVT_INT
    je .from_int
    cmp eax, JVT_BOOL
    je .from_int
    cmp eax, JVT_STR
    je .from_str
    xorpd xmm0, xmm0
    ret
.ret_flt:
    movsd xmm0, [rdi + VAL_DATA]
    ret
.from_int:
    cvtsi2sd xmm0, qword [rdi + VAL_DATA]
    ret
.from_str:
    sub rsp, 24
    mov rsi, [rdi + VAL_LEN]
    mov rdi, [rdi + VAL_DATA]
    mov rdx, rsp
    call str_to_f64
    movsd xmm0, [rsp]
    add rsp, 24
    ret

; f64_to_str(xmm0=val, rdi=buf) -> rax = len (buf >= 48 bytes)
f64_to_str:
    push rbx
    push r12
    push r13
    mov rbx, rdi                ; buf
    xor r12, r12                ; pos

    ucomisd xmm0, xmm0
    jp .is_nan
    movq rax, xmm0
    test rax, rax
    jns .non_neg
    mov byte [rbx], '-'
    inc r12
    andpd xmm0, [rel f64_abs_mask]
.non_neg:
    ucomisd xmm0, [rel f64_1e15]
    jae .is_inf

    cvttsd2si r13, xmm0         ; int part
    cvtsi2sd xmm1, r13
    subsd xmm0, xmm1            ; frac [0, 1)
    mulsd xmm0, [rel f64_1e6]
    addsd xmm0, [rel f64_half]
    cvttsd2si rax, xmm0         ; frac_int (0..1000000)
    cmp rax, 1000000
    jb .no_carry
    inc r13
    sub rax, 1000000
.no_carry:
    push rax                    ; save frac_int
    mov rdi, r13
    lea rsi, [rbx + r12]
    call i64_to_dec
    add r12, rax
    pop rax                     ; frac_int
    test rax, rax
    jz .fin
    mov byte [rbx + r12], '.'
    inc r12
    ; Emit 6 fractional digits
    mov ecx, 6
    lea r8, [rbx + r12 + 5]
.fd_l:
    xor edx, edx
    mov r9d, 10
    div r9
    add dl, '0'
    mov [r8], dl
    dec r8
    dec ecx
    jnz .fd_l
    add r12, 6
    ; Trim trailing zeros
.trim0:
    cmp byte [rbx + r12 - 1], '0'
    jne .fin
    dec r12
    jmp .trim0

.is_nan:
    mov dword [rbx], "NaN"
    mov eax, 3
    jmp .ret
.is_inf:
    lea rdi, [rbx + r12]
    lea rsi, [rel s_inf_str]
    mov edx, 8
    call mem_copy
    add r12, 8
.fin:
    mov byte [rbx + r12], 0
    mov rax, r12
.ret:
    pop r13
    pop r12
    pop rbx
    ret

; val_to_str(rdi=vm, rsi=val, rdx=out_ptr_ptr, rcx=out_len_ptr)
val_to_str:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 56
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx

    mov eax, [r12 + VAL_TYPE]
    cmp eax, JVT_STR
    je .s_str
    cmp eax, JVT_INT
    je .s_int
    cmp eax, JVT_BIGINT
    je .s_int
    cmp eax, JVT_FLOAT
    je .s_flt
    cmp eax, JVT_BOOL
    je .s_bool
    cmp eax, JVT_NODE
    je .s_node
    cmp eax, JVT_FN
    je .s_fn
    cmp eax, JVT_NATIVE_FN
    je .s_fn
    cmp eax, JVT_SYMBOL
    je .s_sym
    cmp eax, JVT_OBJ
    je .s_obj
    cmp eax, JVT_HOBJ
    je .s_hobj
    cmp eax, JVT_ARR
    je .s_arr
    cmp eax, JVT_BYTES
    je .s_obj
    cmp eax, JVT_CTX2D
    je .s_obj
    cmp eax, JVT_WASM
    je .s_obj
    cmp eax, JVT_WS
    je .s_obj
    cmp eax, JVT_WEBGL
    je .s_obj
    cmp eax, JVT_AUDIOCTX
    je .s_obj
    cmp qword [r12 + VAL_DATA], 1
    je .s_js_null
    lea rax, [rel s_kw_undefined]
    mov ecx, 9
    jmp .store
.s_js_null:
    lea rax, [rel s_kw_null]
    mov ecx, 4
    jmp .store
.s_sym:
    ; User/global Symbols (id > 7): encode unique non-colliding key "\x01s<id>"
    ; so distinct Symbol() / Symbol("same") instances never collide as property keys!
    mov eax, [r12 + VAL_DATA]
    cmp eax, 7
    jbe .s_sym_wk
    mov byte [rsp], 1
    mov byte [rsp + 1], 's'
    mov edi, eax
    lea rsi, [rsp + 2]
    call i64_to_dec
    add rax, 2
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, rax
    push rax
    call vm_arena_strdup
    pop rcx
    jmp .store
.s_sym_wk:
    ; Well-known Symbols (1..7): format "Symbol(desc)" (matches Symbol.iterator lookup)
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call es_symbol_desc
    mov r8, [rsp + 8]
    lea rsi, [r8 + 9]
    mov rdi, rbx
    call vm_arena_alloc
    test rax, rax
    jz .s_obj
    push rax
    mov rdi, rax
    lea rsi, [rel s_sym_pfx]
    mov edx, 7
    call mem_copy
    mov rdi, [rsp]
    add rdi, 7
    mov rsi, [rsp + 8]
    mov rdx, [rsp + 16]
    call mem_copy
    pop rax
    mov rcx, [rsp + 8]
    mov byte [rax + rcx + 7], ')'
    mov byte [rax + rcx + 8], 0
    add rcx, 8
    jmp .store

.s_str:
    mov rax, [r12 + VAL_DATA]
    mov rcx, [r12 + VAL_LEN]
    jmp .store

.s_int:
    mov rdi, [r12 + VAL_DATA]
    mov rsi, rsp
    call i64_to_dec
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, rax
    push rax
    call vm_arena_strdup
    pop rcx
    jmp .store

.s_flt:
    movsd xmm0, [r12 + VAL_DATA]
    mov rdi, rsp
    call f64_to_str
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, rax
    push rax
    call vm_arena_strdup
    pop rcx
    jmp .store

.s_bool:
    cmp qword [r12 + VAL_DATA], 0
    je .s_false
    lea rax, [rel s_kw_true]
    mov ecx, 4
    jmp .store
.s_false:
    lea rax, [rel s_kw_false]
    mov ecx, 5
    jmp .store

.s_arr:
    ; Join array with ","
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel s_comma]
    mov ecx, 1
    mov r8, r13
    mov r9, r14
    call vm_harr_join
    jmp .done_raw

.s_node:
    lea rax, [rel s_elem_str]
    mov ecx, 9
    jmp .store
.s_fn:
    lea rax, [rel s_fn_str]
    mov ecx, 10
    jmp .store
.s_hobj:
    ; Unwrap boxed __prim__ or invoke custom toString() on HOBJ!
    sub rsp, 64
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel s_prim_key_vm]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_get_raw
    test eax, eax
    jz .sh_ts
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    mov rcx, r14
    call val_to_str
    add rsp, 64
    jmp .done_raw
.sh_ts:
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel s_toString]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .sh_fb
    cmp dword [rsp + VAL_TYPE], JVT_FN
    je .sh_call
    cmp dword [rsp + VAL_TYPE], JVT_NATIVE_FN
    jne .sh_fb
    cmp qword [rsp + VAL_DATA], 2 ; NFN_OBJ_TOSTRING -> default
    je .sh_fb
.sh_call:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 24]
    call js_call_val
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    je .sh_fb
    mov rdi, rbx
    lea rsi, [rsp + 24]
    mov rdx, r13
    mov rcx, r14
    call val_to_str
    add rsp, 64
    jmp .done_raw
.sh_fb:
    add rsp, 64
.s_obj:
    lea rax, [rel s_obj_str]
    mov ecx, 8

.store:
    mov [r13], rax
    mov [r14], rcx
.done_raw:
    add rsp, 56
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Heap Object Helpers (JVT_HOBJ)
; ============================================================================

; vm_hobj_new(rdi=vm) -> eax = obj_id (0..255) or -1
vm_hobj_new:
    push rbx
    mov rbx, rdi
    ; Sequential allocation if < VM_MAX_OBJS (GC is bump-only, so no dead O(N) free scan!)
    mov eax, [rbx + VM_OBJ_COUNT]
    cmp eax, VM_MAX_OBJS
    jae .oom
    inc dword [rbx + VM_OBJ_COUNT]
    jmp .init
.init:
    imul rcx, rax, HOBJ_SIZE
    lea rdx, [rbx + VM_OBJS_OFF + rcx]
    mov dword [rdx + HOBJ_PROP_COUNT], 0
    mov dword [rdx + HOBJ_FLAGS], OBJF_ACTIVE
    mov qword [rdx + HOBJ_EXTRA], 0
    mov qword [rdx + HOBJ_EXTRA2], 0
    lea r8, [rdx + HOBJ_INLINE]
    mov [rdx + HOBJ_PROPS_PTR], r8
    mov dword [rdx + HOBJ_PROP_CAP], HOBJ_INIT_CAP
    pop rbx
    ret
.oom:
    mov rdi, rbx
    lea rsi, [rel err_oom]
    call vm_set_error
    mov eax, -1
    pop rbx
    ret

; vm_hobj_get_raw(rdi=vm, esi=obj_id, rdx=key, rcx=klen, r8=out_val) -> eax = 1 found, 0 miss
; Own-property raw read (does NOT invoke getter or Proxy trap).
vm_hobj_get_raw:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rdx
    mov r13, rcx
    mov r14, r8
    cmp esi, VM_MAX_OBJS
    jae .miss
    imul rax, rsi, HOBJ_SIZE
    lea r15, [rbx + VM_OBJS_OFF + rax]
    xor r9d, r9d
.loop:
    cmp r9d, [r15 + HOBJ_PROP_COUNT]
    jae .miss
    mov r8, [r15 + HOBJ_PROPS_PTR]
    imul rax, r9, PROP_SIZE
    cmp [r8 + rax + PROP_KEY_LEN], r13
    jne .next
    push rax
    push r9
    mov rdi, [r8 + rax + PROP_KEY_PTR]
    mov rsi, r13
    mov rdx, r12
    mov rcx, r13
    call str_eq
    pop r9
    pop rcx
    test eax, eax
    jnz .found
.next:
    inc r9d
    jmp .loop
.found:
    mov r8, [r15 + HOBJ_PROPS_PTR]
    mov rdi, r14
    lea rsi, [r8 + rcx + PROP_VAL]
    call val_copy
    mov eax, 1
    jmp .ret
.miss:
    xor eax, eax
.ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_hobj_has_own(rdi=vm, esi=obj_id, rdx=key, rcx=klen) -> eax = 1/0
vm_hobj_has_own:
    sub rsp, 32
    mov r8, rsp
    call vm_hobj_get_raw
    add rsp, 32
    ret

; vm_hobj_delete(rdi=vm, esi=obj_id, rdx=key, rcx=klen) -> eax = 1 deleted, 0 not found
vm_hobj_delete:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 80
    mov rbx, rdi
    mov r14d, esi
    mov r12, rdx
    mov r13, rcx
    cmp r14d, VM_MAX_OBJS
    jae .miss
    imul rax, r14, HOBJ_SIZE
    lea r15, [rbx + VM_OBJS_OFF + rax]
    test dword [r15 + HOBJ_FLAGS], OBJF_FROZEN
    jnz .miss
    ; Proxy deleteProperty trap
    test dword [r15 + HOBJ_FLAGS], OBJF_PROXY
    jz .del_own
    mov esi, [r15 + HOBJ_EXTRA2]
    cmp esi, VM_MAX_OBJS
    jae .del_proxy_fwd
    mov rdi, rbx
    lea rdx, [rel s_deleteProp_k]
    mov ecx, 14
    mov r8, rsp
    call vm_hobj_get_raw
    test eax, eax
    jz .del_proxy_fwd
    ; Call handler.deleteProperty(target, key)
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov rax, [r15 + HOBJ_EXTRA]
    mov [rsp + 24 + VAL_DATA], rax
    mov dword [rsp + 48 + VAL_TYPE], JVT_STR
    mov [rsp + 48 + VAL_DATA], r12
    mov [rsp + 48 + VAL_LEN], r13
    mov rdi, rbx
    mov rsi, rsp
    xor edx, edx
    lea rcx, [rsp + 24]
    mov r8d, 2
    lea r9, [rsp + 72]
    sub rsp, 32
    lea r9, [rsp]
    call js_call_val
    mov rdi, rsp
    call val_is_truthy
    add rsp, 32
    jmp .ret
.del_proxy_fwd:
    mov rdi, rbx
    mov esi, [r15 + HOBJ_EXTRA]
    mov rdx, r12
    mov rcx, r13
    call vm_hobj_delete
    jmp .ret
.del_own:
    xor r9d, r9d
.dl:
    cmp r9d, [r15 + HOBJ_PROP_COUNT]
    jae .miss
    mov r8, [r15 + HOBJ_PROPS_PTR]
    imul rax, r9, PROP_SIZE
    cmp [r8 + rax + PROP_KEY_LEN], r13
    jne .dn
    push rax
    push r9
    mov rdi, [r8 + rax + PROP_KEY_PTR]
    mov rsi, r13
    mov rdx, r12
    mov rcx, r13
    call str_eq
    pop r9
    pop rcx
    test eax, eax
    jnz .dfound
.dn:
    inc r9d
    jmp .dl
.dfound:
    ; Swap with last property and decrement HOBJ_PROP_COUNT
    mov eax, [r15 + HOBJ_PROP_COUNT]
    dec eax
    mov [r15 + HOBJ_PROP_COUNT], eax
    cmp r9d, eax
    je .dok
    mov r8, [r15 + HOBJ_PROPS_PTR]
    imul rdx, rax, PROP_SIZE
    lea rdi, [r8 + rcx]
    lea rsi, [r8 + rdx]
    mov edx, PROP_SIZE
    call mem_copy
.dok:
    mov eax, 1
    jmp .ret
.miss:
    xor eax, eax
.ret:
    add rsp, 80
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_hobj_get(rdi=vm, esi=obj_id, rdx=key, rcx=klen, r8=out_val) -> eax = 1 found, 0 miss
; Walks __proto__ prototype chain up to depth 8, invokes Proxy get trap & JVT_ACCESSOR getters!
vm_hobj_get:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 128
    mov rbx, rdi                ; vm
    mov [rsp + 96], esi         ; orig receiver obj_id
    mov r12, rdx                ; key
    mov r13, rcx                ; klen
    mov r14, r8                 ; out_val
    mov ebp, 32                 ; max prototype chain depth (deep custom-element mixin chains)

.proto_walk:
    cmp esi, VM_MAX_OBJS
    jae .miss
    imul rax, rsi, HOBJ_SIZE
    lea r15, [rbx + VM_OBJS_OFF + rax]
    ; Check Proxy get trap on current object (works for BOTH direct Proxy and Proxy in __proto__ chain!)
    test dword [r15 + HOBJ_FLAGS], OBJF_PROXY
    jz .pw_own
    mov [rsp + 100], esi        ; cur proxy obj_id
    ; Load real target JsVal from "__ptgt__" (supports JVT_NODE, JVT_ARR, JVT_FN, JVT_HOBJ!)
    mov rdi, rbx
    lea rdx, [rel s_ptgt_vm]
    mov ecx, 8
    lea r8, [rsp + 24]
    call vm_hobj_get_raw
    test eax, eax
    jnz .pr_got_tgt
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov rax, [r15 + HOBJ_EXTRA]
    mov [rsp + 24 + VAL_DATA], rax
    mov qword [rsp + 24 + VAL_LEN], 0
.pr_got_tgt:
    mov esi, [r15 + HOBJ_EXTRA2] ; handler_id
    cmp esi, VM_MAX_OBJS
    jae .proxy_fwd
    mov rdi, rbx
    lea rdx, [rel s_get_k]
    mov ecx, 3
    mov r8, rsp                 ; trap fn val
    call vm_hobj_get_raw
    test eax, eax
    jz .proxy_fwd
    ; Call handler.get(target, key, receiver) with this = handler!
    mov dword [rsp + 48 + VAL_TYPE], JVT_STR
    mov [rsp + 48 + VAL_DATA], r12
    mov [rsp + 48 + VAL_LEN], r13
    mov ecx, [rsp + 96]
    imul rdx, rcx, HOBJ_SIZE
    mov edx, [rbx + VM_OBJS_OFF + rdx + HOBJ_NODE_REF]
    test edx, edx
    jz .pr_rec_h
    dec edx
    mov dword [rsp + 72 + VAL_TYPE], JVT_NODE
    mov [rsp + 72 + VAL_DATA], rdx
    mov qword [rsp + 72 + VAL_LEN], 0
    jmp .pr_call_g
.pr_rec_h:
    mov dword [rsp + 72 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 72 + VAL_DATA], rcx
    mov qword [rsp + 72 + VAL_LEN], 0
.pr_call_g:
    sub rsp, 64
    ; Preserve caller's VM_LAST_LV (24 bytes) across Proxy get trap!
    lea rdi, [rsp + 32]
    lea rsi, [rbx + VM_LAST_LV]
    mov edx, LV_SIZE
    call mem_copy
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov rax, [r15 + HOBJ_EXTRA2]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    lea rsi, [rsp + 64]
    mov rdx, rsp                ; this = handler!
    lea rcx, [rsp + 64 + 24]
    mov r8d, 3
    mov r9, r14
    call js_call_val
    lea rdi, [rbx + VM_LAST_LV]
    lea rsi, [rsp + 32]
    mov edx, LV_SIZE
    call mem_copy
    add rsp, 64
    mov eax, 1
    jmp .ret
.proxy_fwd:
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    je .pf_hobj
    cmp dword [rsp + 24 + VAL_TYPE], JVT_NODE
    jne .miss
    mov rdi, rbx
    mov esi, [rsp + 24 + VAL_DATA]
    mov rdx, r12
    mov rcx, r13
    mov r8, r14
    call es_dom_get_prop
    jmp .ret
.pf_hobj:
    mov esi, [rsp + 24 + VAL_DATA]
    cmp esi, VM_MAX_OBJS
    jae .miss
    dec ebp
    jz .miss
    jmp .proto_walk

.pw_own:
    xor r9d, r9d
.loop:
    cmp r9d, [r15 + HOBJ_PROP_COUNT]
    jae .try_proto
    mov r8, [r15 + HOBJ_PROPS_PTR]
    imul rax, r9, PROP_SIZE
    cmp [r8 + rax + PROP_KEY_LEN], r13
    jne .next
    push rax
    push r9
    push rsi
    mov rdi, [r8 + rax + PROP_KEY_PTR]
    mov rsi, r13
    mov rdx, r12
    mov rcx, r13
    call str_eq
    pop rsi
    pop r9
    pop rcx
    test eax, eax
    jnz .found
.next:
    inc r9d
    jmp .loop

.try_proto:
    dec ebp
    jz .miss
    xor r9d, r9d
.ploop:
    cmp r9d, [r15 + HOBJ_PROP_COUNT]
    jae .try_obj_proto
    mov r8, [r15 + HOBJ_PROPS_PTR]
    imul rax, r9, PROP_SIZE
    cmp qword [r8 + rax + PROP_KEY_LEN], 9
    jne .pnext
    push rax
    push r9
    mov rdi, [r8 + rax + PROP_KEY_PTR]
    mov esi, 9
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    call str_eq
    pop r9
    pop rcx
    test eax, eax
    jnz .pfound
.pnext:
    inc r9d
    jmp .ploop
.pfound:
    mov r8, [r15 + HOBJ_PROPS_PTR]
    cmp dword [r8 + rcx + PROP_VAL + VAL_TYPE], JVT_HOBJ
    jne .miss
    mov esi, [r8 + rcx + PROP_VAL + VAL_DATA]
    jmp .proto_walk
.try_obj_proto:
    ; Fall back to Object.prototype once (if not already on Object.prototype and key != "__proto__")
    cmp esi, [rbx + VM_PROTO_OBJ]
    je .miss
    cmp r13, 9
    jne .hop_op
    mov rdi, r12
    mov rsi, 9
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    call str_eq
    test eax, eax
    jnz .miss
.hop_op:
    ; If current object is a Promise, hop to Promise.prototype (g_proto_prom) first!
    test dword [r15 + HOBJ_FLAGS], OBJF_PROMISE
    jz .hop_real_op
    mov eax, [rel g_proto_prom]
    cmp esi, eax
    je .hop_real_op
    cmp eax, VM_MAX_OBJS
    jae .hop_real_op
    mov esi, eax
    mov ebp, 2
    jmp .proto_walk
.hop_real_op:
    mov esi, [rbx + VM_PROTO_OBJ]
    cmp esi, VM_MAX_OBJS
    jae .miss
    mov ebp, 1
    jmp .proto_walk

.found:
    mov r8, [r15 + HOBJ_PROPS_PTR]
    cmp dword [r8 + rcx + PROP_VAL + VAL_TYPE], JVT_ACCESSOR
    je .invoke_getter
    mov rdi, r14
    lea rsi, [r8 + rcx + PROP_VAL]
    call val_copy
    mov eax, 1
    jmp .ret
.invoke_getter:
    mov eax, [r8 + rcx + PROP_VAL + VAL_DATA] ; get_fn (bit 30 = JVT_NATIVE_FN)
    test eax, eax
    js .get_undef
    mov dword [rsp + VAL_TYPE], JVT_FN
    test eax, 0x40000000
    jz .ig_fn
    and eax, 0x3FFFFFFF
    mov dword [rsp + VAL_TYPE], JVT_NATIVE_FN
.ig_fn:
    mov [rsp + VAL_DATA], rax
    mov ecx, [rsp + 96]
    imul rdx, rcx, HOBJ_SIZE
    mov edx, [rbx + VM_OBJS_OFF + rdx + HOBJ_NODE_REF]
    test edx, edx
    jz .ig_hobj
    dec edx
    mov dword [rsp + 24 + VAL_TYPE], JVT_NODE
    mov [rsp + 24 + VAL_DATA], rdx
    jmp .ig_call
.ig_hobj:
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 24 + VAL_DATA], rcx
.ig_call:
    ; Preserve caller's VM_LAST_LV (24 bytes) across getter call so `obj.prop = val` never clobbers lval!
    sub rsp, 32
    lea rdi, [rsp]
    lea rsi, [rbx + VM_LAST_LV]
    mov edx, LV_SIZE
    call mem_copy
    mov rdi, rbx
    lea rsi, [rsp + 32]
    lea rdx, [rsp + 32 + 24]
    xor ecx, ecx
    xor r8d, r8d
    mov r9, r14
    call js_call_val
    lea rdi, [rbx + VM_LAST_LV]
    lea rsi, [rsp]
    mov edx, LV_SIZE
    call mem_copy
    add rsp, 32
    mov eax, 1
    jmp .ret
.get_undef:
    mov rdi, r14
    call val_set_null
    mov eax, 1
    jmp .ret
.miss:
    xor eax, eax
.ret:
    add rsp, 128
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_hobj_define(rdi=vm, esi=obj_id, rdx=key, rcx=klen, r8=val_ptr) -> bypasses setters (Object.defineProperty)
vm_hobj_define:
    mov r9d, 1
    jmp vm_hobj_set_core

; vm_hobj_set(rdi=vm, esi=obj_id, rdx=key, rcx=klen, r8=val_ptr) -> eax = 0 ok, -1 err
; Honors OBJF_FROZEN, Proxy set trap, and JVT_ACCESSOR setters!
vm_hobj_set:
    xor r9d, r9d
vm_hobj_set_core:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 160
    mov rbx, rdi                ; vm
    mov [rsp + 128], esi        ; obj_id
    mov [rsp + 132], r9d        ; is_define (bypass setters)
    mov r12, rdx                ; key
    mov r13, rcx                ; klen
    mov r14, r8                 ; val_ptr
    cmp esi, VM_MAX_OBJS
    jae .fail
    imul rax, rsi, HOBJ_SIZE
    lea r15, [rbx + VM_OBJS_OFF + rax]
    test dword [r15 + HOBJ_FLAGS], OBJF_FROZEN
    jnz .ok_ret
    ; Proxy set trap (bypassed when is_define != 0 so .c_proxy can store __ptgt__!)
    cmp dword [rsp + 132], 0
    jne .own_set
    test dword [r15 + HOBJ_FLAGS], OBJF_PROXY
    jz .own_set
    ; Shared Proxy set handler: r15 = proxy HOBJ*, [rsp+128] = orig receiver obj_id
.do_proxy_set:
    ; Load real target JsVal from "__ptgt__" (fallback JVT_HOBJ(HOBJ_EXTRA))
    mov rax, r15
    sub rax, rbx
    sub rax, VM_OBJS_OFF
    xor edx, edx
    mov ecx, HOBJ_SIZE
    div rcx                     ; eax = proxy_id
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_ptgt_vm]
    mov ecx, 8
    lea r8, [rsp + 24]
    call vm_hobj_get_raw
    test eax, eax
    jnz .prs_got_tgt
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov rax, [r15 + HOBJ_EXTRA]
    mov [rsp + 24 + VAL_DATA], rax
    mov qword [rsp + 24 + VAL_LEN], 0
.prs_got_tgt:
    mov esi, [r15 + HOBJ_EXTRA2]
    cmp esi, VM_MAX_OBJS
    jae .pr_set_fwd
    mov rdi, rbx
    lea rdx, [rel s_set_k]
    mov ecx, 3
    mov r8, rsp
    call vm_hobj_get_raw
    test eax, eax
    jz .pr_set_fwd
    ; handler.set(target, key, val, receiver) with this = handler!
    mov dword [rsp + 48 + VAL_TYPE], JVT_STR
    mov [rsp + 48 + VAL_DATA], r12
    mov [rsp + 48 + VAL_LEN], r13
    lea rdi, [rsp + 72]
    mov rsi, r14
    call val_copy
    sub rsp, 64
    ; [rsp..23]=handler this, [rsp+24..47]=ret_val
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov rax, [r15 + HOBJ_EXTRA2]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    lea rsi, [rsp + 64]
    mov rdx, rsp                ; this = handler!
    lea rcx, [rsp + 64 + 24]    ; args: target, key, val
    mov r8d, 3
    lea r9, [rsp + 24]
    call js_call_val
    add rsp, 64
    jmp .ok_ret
.pr_set_fwd:
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    je .prs_fwd_h
    cmp dword [rsp + 24 + VAL_TYPE], JVT_NODE
    jne .ok_ret
    mov rdi, rbx
    mov esi, [rsp + 24 + VAL_DATA]
    mov rdx, r12
    mov rcx, r13
    mov r8, r14
    call es_dom_set_prop
    jmp .ok_ret
.prs_fwd_h:
    mov rdi, rbx
    mov esi, [rsp + 24 + VAL_DATA]
    mov rdx, r12
    mov rcx, r13
    mov r8, r14
    call vm_hobj_set
    jmp .ret

.own_set:
    xor ecx, ecx
.loop:
    cmp ecx, [r15 + HOBJ_PROP_COUNT]
    jae .chk_proto_set
    mov r8, [r15 + HOBJ_PROPS_PTR]
    imul rax, rcx, PROP_SIZE
    cmp [r8 + rax + PROP_KEY_LEN], r13
    jne .next
    push rcx
    push rax
    mov rdi, [r8 + rax + PROP_KEY_PTR]
    mov rsi, r13
    mov rdx, r12
    mov rcx, r13
    call str_eq
    pop rdx
    pop rcx
    test eax, eax
    jnz .upd
.next:
    inc ecx
    jmp .loop

.chk_proto_set:
    ; ES6 [[Set]]: if is_define == 0 and key != "__proto__", walk __proto__ chain for
    ; Proxy set traps (e.g. Reflect.construct) and inherited JVT_ACCESSOR setters!
    cmp dword [rsp + 132], 0
    jne .add
    cmp dword [r14 + VAL_TYPE], JVT_ACCESSOR
    je .add
    cmp r13, 9
    jne .cps_walk_init
    mov rdi, r12
    mov rsi, 9
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    call str_eq
    test eax, eax
    jnz .add
.cps_walk_init:
    mov [rsp + 144], r15        ; save original HOBJ* in case we fall through to .add
    mov ecx, [rsp + 128]        ; cur obj_id
    mov dword [rsp + 136], 32   ; max prototype depth
.cps_step:
    dec dword [rsp + 136]
    jz .cps_done
    mov rdi, rbx
    mov esi, ecx
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_get_raw
    test eax, eax
    jz .cps_done
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    jne .cps_done
    mov ecx, [rsp + VAL_DATA]
    cmp ecx, VM_MAX_OBJS
    jae .cps_done
    imul rax, rcx, HOBJ_SIZE
    lea r15, [rbx + VM_OBJS_OFF + rax]
    ; Ancestor is a Proxy -> invoke its set trap!
    test dword [r15 + HOBJ_FLAGS], OBJF_PROXY
    jnz .do_proxy_set
    ; Check ancestor's own properties for JVT_ACCESSOR matching key
    xor r9d, r9d
.cps_scan:
    cmp r9d, [r15 + HOBJ_PROP_COUNT]
    jae .cps_step
    mov r8, [r15 + HOBJ_PROPS_PTR]
    imul rax, r9, PROP_SIZE
    cmp [r8 + rax + PROP_KEY_LEN], r13
    jne .cps_snext
    push rcx
    push r9
    push rax
    mov rdi, [r8 + rax + PROP_KEY_PTR]
    mov rsi, r13
    mov rdx, r12
    mov rcx, r13
    call str_eq
    pop rdx
    pop r9
    pop rcx
    test eax, eax
    jnz .cps_found
.cps_snext:
    inc r9d
    jmp .cps_scan
.cps_found:
    mov r8, [r15 + HOBJ_PROPS_PTR]
    cmp dword [r8 + rdx + PROP_VAL + VAL_TYPE], JVT_ACCESSOR
    jne .cps_done               ; inherited data property -> shadow with own prop on receiver!
    ; Inherited accessor! Invoke setter with this = original receiver!
    mov eax, [r8 + rdx + PROP_VAL + VAL_DATA + 4] ; set_fn (bit 30 = JVT_NATIVE_FN)
    test eax, eax
    js .ok_ret                  ; getter-only accessor -> no-op (non-strict)
    mov dword [rsp + VAL_TYPE], JVT_FN
    test eax, 0x40000000
    jz .cps_fn
    and eax, 0x3FFFFFFF
    mov dword [rsp + VAL_TYPE], JVT_NATIVE_FN
.cps_fn:
    mov [rsp + VAL_DATA], rax
    mov ecx, [rsp + 128]
    imul rdx, rcx, HOBJ_SIZE
    mov edx, [rbx + VM_OBJS_OFF + rdx + HOBJ_NODE_REF]
    test edx, edx
    jz .cps_rec_h
    dec edx
    mov dword [rsp + 24 + VAL_TYPE], JVT_NODE
    mov [rsp + 24 + VAL_DATA], rdx
    mov qword [rsp + 24 + VAL_LEN], 0
    jmp .cps_call
.cps_rec_h:
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 24 + VAL_DATA], rcx
    mov qword [rsp + 24 + VAL_LEN], 0
.cps_call:
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 24]
    mov rcx, r14
    mov r8d, 1
    lea r9, [rsp + 96]
    call js_call_val
    jmp .ok_ret
.cps_done:
    mov r15, [rsp + 144]        ; restore original HOBJ*
.add:
    mov ecx, [r15 + HOBJ_PROP_COUNT]
    cmp ecx, [r15 + HOBJ_PROP_CAP]
    jb .add_fit
    ; Grow HOBJ_PROPS_PTR (16 -> 32 -> 64 -> ... up to HOBJ_MAX_CAP)
    mov eax, [r15 + HOBJ_PROP_CAP]
    shl eax, 1
    jnz .add_chk_max
    mov eax, 32
.add_chk_max:
    cmp eax, HOBJ_MAX_CAP
    jbe .add_cap_ok
    cmp ecx, HOBJ_MAX_CAP
    jae .fail
    mov eax, HOBJ_MAX_CAP
.add_cap_ok:
    mov [rsp + 8], eax          ; new_cap
    mov [rsp + 12], ecx         ; old_cnt
    imul rsi, rax, PROP_SIZE
    mov rdi, rbx
    call vm_arena_alloc
    test rax, rax
    jz .fail
    mov [rsp], rax              ; new_ptr
    mov rdi, rax
    mov rsi, [r15 + HOBJ_PROPS_PTR]
    mov edx, [rsp + 12]
    imul rdx, rdx, PROP_SIZE
    test rdx, rdx
    jz .add_no_cp
    call mem_copy
.add_no_cp:
    mov rax, [rsp]
    mov [r15 + HOBJ_PROPS_PTR], rax
    mov eax, [rsp + 8]
    mov [r15 + HOBJ_PROP_CAP], eax
    mov ecx, [rsp + 12]
.add_fit:
    imul rdx, rcx, PROP_SIZE
    mov [rsp], rdx
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call vm_arena_strdup
    test rax, rax
    jz .fail
    inc dword [r15 + HOBJ_PROP_COUNT]
    mov rdx, [rsp]
    mov r8, [r15 + HOBJ_PROPS_PTR]
    mov [r8 + rdx + PROP_KEY_PTR], rax
    mov [r8 + rdx + PROP_KEY_LEN], r13
    jmp .do_copy
.upd:
    ; Object.defineProperty bypasses setters and replaces/converts accessor slots!
    cmp dword [rsp + 132], 0
    jne .do_copy
    ; If existing slot is JVT_ACCESSOR and new value is NOT JVT_ACCESSOR, invoke setter!
    cmp dword [r14 + VAL_TYPE], JVT_ACCESSOR
    je .do_copy
    mov r8, [r15 + HOBJ_PROPS_PTR]
    cmp dword [r8 + rdx + PROP_VAL + VAL_TYPE], JVT_ACCESSOR
    jne .do_copy
    mov eax, [r8 + rdx + PROP_VAL + VAL_DATA + 4] ; set_fn (bit 30 = JVT_NATIVE_FN)
    test eax, eax
    js .ok_ret
    mov dword [rsp + VAL_TYPE], JVT_FN
    test eax, 0x40000000
    jz .upd_fn
    and eax, 0x3FFFFFFF
    mov dword [rsp + VAL_TYPE], JVT_NATIVE_FN
.upd_fn:
    mov [rsp + VAL_DATA], rax
    mov ecx, [rsp + 128]
    imul rdx, rcx, HOBJ_SIZE
    mov edx, [rbx + VM_OBJS_OFF + rdx + HOBJ_NODE_REF]
    test edx, edx
    jz .is_hobj
    dec edx
    mov dword [rsp + 24 + VAL_TYPE], JVT_NODE
    mov [rsp + 24 + VAL_DATA], rdx
    jmp .is_call
.is_hobj:
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 24 + VAL_DATA], rcx
.is_call:
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 24]
    mov rcx, r14
    mov r8d, 1
    lea r9, [rsp + 96]
    call js_call_val
    jmp .ok_ret
.do_copy:
    mov r8, [r15 + HOBJ_PROPS_PTR]
    lea rdi, [r8 + rdx + PROP_VAL]
    mov rsi, r14
    call val_copy
    ; If writing to global window HOBJ, keep any existing global scope 0 var in sync!
    mov eax, [rsp + 128]
    cmp eax, [rbx + VM_WINDOW_OBJ]
    jne .ok_ret
    mov ecx, [rbx + VM_SCOPES_OFF + SCP_COUNT]
    mov r9, [rbx + VM_SCOPES_OFF + SCP_VARS_PTR]
    test r9, r9
    jz .ok_ret
    mov r10, r13
.w_sync_l:
    test ecx, ecx
    jz .ok_ret
    dec ecx
    mov rax, rcx
    shl rax, 6
    lea r8, [r9 + rax]
    cmp [r8 + VAR_NAME_LEN], r10d
    jne .w_sync_l
    push rcx
    push r9
    push r10
    push r8
    lea rdi, [r8 + VAR_NAME]
    cmp r10, 31
    jbe .w_sync_in
    mov rdi, [r8 + VAR_NAME]
.w_sync_in:
    mov rsi, r10
    mov rdx, r12
    mov rcx, r10
    call str_eq
    pop r8
    pop r10
    pop r9
    pop rcx
    test eax, eax
    jz .w_sync_l
    lea rdi, [r8 + VAR_VAL]
    mov rsi, r14
    call val_copy
.ok_ret:
    xor eax, eax
    jmp .ret
.fail:
    mov eax, -1
.ret:
    add rsp, 160
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; vm_get_fn_obj(rdi=vm, esi=fn_idx) -> eax = HOBJ id (lazily creates .prototype!)
; ============================================================================
vm_get_fn_obj:
    push rbx
    push r12
    push r13
    sub rsp, 32
    mov rbx, rdi
    mov r12d, esi
    cmp r12d, [rbx + VM_FN_COUNT]
    jae .bad
    imul rax, r12, FN_SIZE
    mov ecx, [rbx + VM_FUNCS_OFF + rax + FN_OBJ_ID]
    test ecx, ecx
    jns .have
    ; Lazily allocate backing HOBJ + .prototype HOBJ
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .bad
    mov r13d, eax
    imul rcx, r12, FN_SIZE
    mov [rbx + VM_FUNCS_OFF + rcx + FN_OBJ_ID], r13d
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .ret_r13
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    push rax
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_prototype]
    mov ecx, 9
    lea r8, [rsp + 8]
    call vm_hobj_set
    ; proto.constructor = fn
    pop rsi
    mov dword [rsp + VAL_TYPE], JVT_FN
    mov [rsp + VAL_DATA], r12
    mov rdi, rbx
    lea rdx, [rel s_constructor]
    mov ecx, 11
    mov r8, rsp
    call vm_hobj_set
.ret_r13:
    mov eax, r13d
    jmp .done
.have:
    mov eax, ecx
    jmp .done
.bad:
    mov eax, -1
.done:
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; vm_get_builtin_expando(rdi=vm, esi=obj_id) -> eax = HOBJ id (or -1)
; ============================================================================
vm_get_builtin_expando:
    cmp esi, 128
    jae .bad
    lea rcx, [rel g_builtin_obj_expando]
    mov eax, [rcx + rsi * 4]
    test eax, eax
    jns .ret
    push rbx
    mov ebx, esi
    call vm_hobj_new
    test eax, eax
    js .bad2
    lea rcx, [rel g_builtin_obj_expando]
    mov [rcx + rbx * 4], eax
    pop rbx
.ret:
    ret
.bad2:
    pop rbx
.bad:
    mov eax, -1
    ret

; ============================================================================
; vm_get_node_expando(rdi=vm, esi=node_idx) -> eax = HOBJ id
; Enables arbitrary JS expando properties on DOM nodes (Preact/React/htmx!)
; ============================================================================
; Direct-mapped O(1) node expando table: VM_EXPANDOS_OFF[node_idx] = hobj_id + 1 (0 = none)
; Supports up to 65,536 nodes (262,144 bytes) in constant time!
vm_peek_node_expando:
    cmp esi, 65536
    jae .miss
    mov eax, [rdi + VM_EXPANDOS_OFF + rsi*4]
    test eax, eax
    jz .miss
    dec eax
    ret
.miss:
    mov eax, -1
    ret

; vm_node_has_accessor(rdi=vm, esi=node_idx, rdx=key, rcx=klen) -> eax (1 if expando/proto chain defines JVT_ACCESSOR)
global vm_node_has_accessor
vm_node_has_accessor:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                 ; [rsp..23] = tmp JsVal
    mov rbx, rdi
    mov r12, rdx
    mov r13, rcx
    call vm_peek_node_expando
    test eax, eax
    js .no
    mov r14d, eax               ; cur obj_id
    mov r15d, 16                ; max proto depth
.walk:
    cmp r14d, VM_MAX_OBJS
    jae .no
    mov rdi, rbx
    mov esi, r14d
    mov rdx, r12
    mov rcx, r13
    mov r8, rsp
    call vm_hobj_get_raw
    test eax, eax
    jz .next_proto
    cmp dword [rsp + VAL_TYPE], JVT_ACCESSOR
    je .yes
    jmp .no
.next_proto:
    dec r15d
    jz .no
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_get_raw
    test eax, eax
    jz .no
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    jne .no
    mov r14d, [rsp + VAL_DATA]
    jmp .walk
.yes:
    mov eax, 1
    jmp .ret
.no:
    xor eax, eax
.ret:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

vm_get_node_expando:
    push rbx
    push r12
    mov rbx, rdi
    mov r12d, esi
    cmp r12d, 65536
    jae .bad
    mov eax, [rbx + VM_EXPANDOS_OFF + r12*4]
    test eax, eax
    jz .alloc
    dec eax
    pop r12
    pop rbx
    ret
.alloc:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .bad
    lea ecx, [eax + 1]
    mov [rbx + VM_EXPANDOS_OFF + r12*4], ecx
    inc dword [rbx + VM_EXPANDO_CNT]
    imul rdx, rax, HOBJ_SIZE
    lea ecx, [r12d + 1]
    mov [rbx + VM_OBJS_OFF + rdx + HOBJ_NODE_REF], ecx
    ; Link default W3C DOM prototype (HTMLElement/ShadowRoot/DocumentFragment/Node)
    push rax
    sub rsp, 32
    mov edx, [rbx + VM_PROTO_NODE]
    mov r8, [rbx + VM_DOC]
    test r8, r8
    jz .set_np
    cmp r12d, [r8 + DOC_NODE_COUNT]
    jae .set_np
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    mov ecx, [r9 + rcx + NODE_TYPE]
    cmp ecx, NODE_ELEMENT
    je .set_np
    cmp ecx, 5                  ; NODE_FRAGMENT
    je .np_frag
    mov edx, [rel g_proto_node_base]
    jmp .set_np
.np_frag:
    mov rdi, r8
    mov esi, r12d
    call dom_get_shadow_host
    test eax, eax
    js .np_plain_frag
    mov edx, [rel g_proto_shadow]
    jmp .set_np
.np_plain_frag:
    mov edx, [rel g_proto_docfrag]
.set_np:
    cmp edx, VM_MAX_OBJS
    jae .np_done
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], rdx
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 32]
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_define
.np_done:
    add rsp, 32
    pop rax
    pop r12
    pop rbx
    ret
.bad:
    mov eax, -1
    pop r12
    pop rbx
    ret

; ============================================================================
; js_call_val(rdi=vm, rsi=callee_val, rdx=this_val_or_0, rcx=args, r8d=argc, r9=out_val)
; Universal callable invoker: JVT_FN, JVT_NATIVE_FN, Proxy apply trap
; ============================================================================
js_call_val:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64                 ; [rsp..23]=saved_this, [rsp+24..47]=tmp_val
    mov rbx, rdi
    mov r12, rsi                ; callee
    mov r13, rdx                ; this_val or 0
    mov r14, rcx                ; args
    mov r15d, r8d               ; argc
    mov [rsp + 48], r9          ; out_val

    mov rdi, r9
    call val_set_null
    test r12, r12
    jz .done

    mov eax, [r12 + VAL_TYPE]
    cmp eax, JVT_FN
    je .call_fn
    cmp eax, JVT_NATIVE_FN
    je .call_nfn
    cmp eax, JVT_HOBJ
    je .call_proxy
    cmp eax, JVT_OBJ
    je .call_obj
    jmp .done

.call_obj:
    mov rax, [r12 + VAL_DATA]
    cmp rax, OBJ_PROM_RESOLVE_FN
    je .co_prom_res
    cmp rax, OBJ_PROM_REJECT_FN
    je .co_prom_rej
    ; Forward any other callable built-in JVT_OBJ (setTimeout, fetch, Error, etc.) via stack PF_FRAME
    sub rsp, PF_FRAME
    lea rdi, [rsp + PF_OBJ]
    mov rsi, r12
    call val_copy
    mov [rsp + PF_ARGC], r15
    mov dword [rsp + PF_IS_NEW], 0
    xor ecx, ecx
.co_cp_args:
    cmp ecx, r15d
    jae .co_run_es
    cmp ecx, 16
    jae .co_run_es
    imul rax, rcx, VAL_SIZE
    push rcx
    lea rdi, [rsp + 8 + PF_ARGS + rax]
    lea rsi, [r14 + rax]
    call val_copy
    pop rcx
    inc ecx
    jmp .co_cp_args
.co_run_es:
    mov rax, [r12 + VAL_DATA]
    cmp rax, OBJ_SETTIMEOUT_FN
    je .co_setto
    cmp rax, OBJ_RAF_FN
    je .co_raf
    cmp rax, OBJ_FETCH_FN
    je .co_fetch
    cmp rax, OBJ_PARSEINT_FN
    je .co_pint
    cmp rax, OBJ_PARSEFLOAT_FN
    je .co_pflt
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, [rsp + PF_FRAME + 48]
    call es_exec_ctor
    test eax, eax
    jnz .co_es_done
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, [rsp + PF_FRAME + 48]
    call vm_exec_p5_ctor
.co_es_done:
    add rsp, PF_FRAME
    jmp .done
.co_setto:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, [rsp + PF_FRAME + 48]
    call vm_exec_settimeout
    jmp .co_es_done
.co_raf:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, [rsp + PF_FRAME + 48]
    call vm_exec_raf
    jmp .co_es_done
.co_fetch:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, [rsp + PF_FRAME + 48]
    call vm_exec_fetch
    jmp .co_es_done
.co_pint:
    mov rdx, [rsp + PF_FRAME + 48]
    cmp qword [rsp + PF_ARGC], 1
    jb .co_es_done
    push rdx
    lea rdi, [rsp + 8 + PF_ARGS]
    call val_to_int
    pop rdx
    mov dword [rdx + VAL_TYPE], JVT_INT
    mov [rdx + VAL_DATA], rax
    jmp .co_es_done
.co_pflt:
    mov rdx, [rsp + PF_FRAME + 48]
    cmp qword [rsp + PF_ARGC], 1
    jb .co_es_done
    push rdx
    lea rdi, [rsp + 8 + PF_ARGS]
    call val_to_f64
    pop rdx
    mov dword [rdx + VAL_TYPE], JVT_FLOAT
    movsd [rdx + VAL_DATA], xmm0
    jmp .co_es_done
.co_prom_res:
    xor ecx, ecx
    jmp .co_prom_do
.co_prom_rej:
    mov ecx, 1
.co_prom_do:
    lea rdx, [rsp + 24]
    mov rdi, rdx
    push rcx
    call val_set_null
    pop rcx
    test r15d, r15d
    jz .co_prom_go
    mov rdx, r14
.co_prom_go:
    mov rdi, rbx
    mov esi, [r12 + VAL_EXTRA]
    call vm_promise_settle
    jmp .done

.call_fn:
    ; Save & set VM_THIS_VAL per ES5 strict/non-strict this coercion rules
    mov rdi, rsp
    lea rsi, [rbx + VM_THIS_VAL]
    call val_copy
    mov eax, [r12 + VAL_DATA]
    imul rcx, rax, FN_SIZE
    mov edx, [rbx + VM_FUNCS_OFF + rcx + FN_FLAGS]
    test r13, r13
    jnz .cf_has_this
    ; Plain call (no explicit this): strict -> undefined, non-strict -> window if currently null/undef
    test edx, FN_FLAG_STRICT
    jz .cf_nonstrict_plain
    lea rdi, [rbx + VM_THIS_VAL]
    call val_set_null
    jmp .cf_go
.cf_nonstrict_plain:
    cmp dword [rbx + VM_THIS_VAL + VAL_TYPE], JVT_NULL
    jne .cf_go
    mov dword [rbx + VM_THIS_VAL + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_WINDOW_OBJ]
    mov [rbx + VM_THIS_VAL + VAL_DATA], rax
    mov qword [rbx + VM_THIS_VAL + VAL_LEN], 0
    jmp .cf_go
.cf_has_this:
    test edx, FN_FLAG_STRICT
    jnz .cf_copy_this
    mov eax, [r13 + VAL_TYPE]
    cmp eax, JVT_NULL
    je .cf_win_this
    cmp eax, JVT_INT
    je .cf_box_this
    cmp eax, JVT_FLOAT
    je .cf_box_this
    cmp eax, JVT_BOOL
    je .cf_box_this
    cmp eax, JVT_STR
    je .cf_box_this
.cf_copy_this:
    lea rdi, [rbx + VM_THIS_VAL]
    mov rsi, r13
    call val_copy
    jmp .cf_go
.cf_win_this:
    mov dword [rbx + VM_THIS_VAL + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_WINDOW_OBJ]
    mov [rbx + VM_THIS_VAL + VAL_DATA], rax
    mov qword [rbx + VM_THIS_VAL + VAL_LEN], 0
    jmp .cf_go
.cf_box_this:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .cf_copy_this
    push rax
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_prim_key_vm]
    mov ecx, 8
    mov r8, r13
    call vm_hobj_set
    pop rax
    mov dword [rbx + VM_THIS_VAL + VAL_TYPE], JVT_HOBJ
    mov [rbx + VM_THIS_VAL + VAL_DATA], rax
    mov qword [rbx + VM_THIS_VAL + VAL_LEN], 0
.cf_go:
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    mov rdx, r14
    mov ecx, r15d
    mov r8, [rsp + 48]
    call js_call_fn
    lea rdi, [rbx + VM_THIS_VAL]
    mov rsi, rsp
    call val_copy
    jmp .done

.call_nfn:
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    mov rdx, r13
    mov rcx, r14
    mov r8d, r15d
    mov r9, [rsp + 48]
    call es_call_native_fn
    jmp .done

.call_proxy:
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rcx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_PROXY
    jz .done
    mov esi, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2]
    cmp esi, VM_MAX_OBJS
    jae .done
    push rcx
    mov rdi, rbx
    lea rdx, [rel s_apply_k]
    mov ecx, 5
    lea r8, [rsp + 8 + 24]
    call vm_hobj_get_raw
    pop rcx
    test eax, eax
    jz .done
    ; Call handler.apply(target, thisArg, argsArr)
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 56], eax
    xor ecx, ecx
.pa_l:
    cmp ecx, r15d
    jae .pa_go
    push rcx
    imul rax, rcx, VAL_SIZE
    mov rdi, rbx
    mov esi, [rsp + 8 + 56]
    lea rdx, [r14 + rax]
    call vm_harr_push
    pop rcx
    inc ecx
    jmp .pa_l
.pa_go:
    sub rsp, 80
    mov eax, [r12 + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_target]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_get_raw
    lea rdi, [rsp + 24]
    test r13, r13
    jz .pa_nt
    mov rsi, r13
    call val_copy
    jmp .pa_a3
.pa_nt:
    call val_set_null
.pa_a3:
    mov dword [rsp + 48 + VAL_TYPE], JVT_ARR
    mov eax, [rsp + 80 + 56]
    mov [rsp + 48 + VAL_DATA], rax
    mov rdi, rbx
    lea rsi, [rsp + 80 + 24]
    xor edx, edx
    mov rcx, rsp
    mov r8d, 3
    mov r9, [rsp + 80 + 48]
    call js_call_val
    add rsp, 80

.done:
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Heap Array Helpers (JVT_ARR)
; ============================================================================

; vm_harr_new(rdi=vm, esi=init_cap) -> eax = arr_id or -1
vm_harr_new:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12d, esi
    cmp r12d, 8
    jae .cap_ok
    mov r12d, 8
.cap_ok:
    mov eax, [rbx + VM_ARR_COUNT]
    cmp eax, [rbx + VM_ARRS_CAP]
    jb .slot_ok
    ; Dynamically double array descriptor table (up to VM_ARRS_HARD_CAP)
    mov ecx, [rbx + VM_ARRS_CAP]
    mov edx, ecx
    shl edx, 1
    cmp edx, VM_ARRS_HARD_CAP
    ja .oom
    push rcx
    push rdx
    mov rdi, rdx
    shl rdi, 5
    call mem_alloc_pages
    pop rdx
    pop rcx
    test rax, rax
    jz .oom
    push rax
    push rcx
    push rdx
    mov rdi, rax
    mov rsi, [rbx + VM_ARRS_PTR]
    mov rdx, rcx
    shl rdx, 5
    call mem_copy
    mov rdi, [rbx + VM_ARRS_PTR]
    mov rsi, [rsp + 8]
    shl rsi, 5
    call mem_free_pages
    pop rdx
    pop rcx
    pop rax
    mov [rbx + VM_ARRS_PTR], rax
    mov [rbx + VM_ARRS_CAP], edx
    mov eax, [rbx + VM_ARR_COUNT]
.slot_ok:
    mov r13d, eax
    inc dword [rbx + VM_ARR_COUNT]
    jmp .alloc_arr
.alloc_arr:
    imul rsi, r12, VAL_SIZE
    mov rdi, rbx
    call vm_arena_alloc
    test rax, rax
    jz .fail
    mov rcx, r13
    shl rcx, 5
    mov rdx, [rbx + VM_ARRS_PTR]
    add rdx, rcx
    mov dword [rdx + HARR_LEN], 0
    mov [rdx + HARR_CAP], r12d
    mov [rdx + HARR_DATA], rax
    mov dword [rdx + HARR_FLAGS], 1
    mov dword [rdx + HARR_ALLOC_SZ], 0
    mov dword [rdx + HARR_RAW_ID], -1
    mov dword [rdx + HARR_EXP_OBJ], -1
    mov eax, r13d
    pop r13
    pop r12
    pop rbx
    ret
.oom:
    mov rdi, rbx
    lea rsi, [rel err_oom]
    call vm_set_error
.fail:
    mov eax, -1
    pop r13
    pop r12
    pop rbx
    ret

; vm_harr_ensure(rdi=vm, rsi=arr_desc_ptr, edx=need_cap) -> eax = 0 ok, -1 err
vm_harr_ensure:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    cmp edx, [r12 + HARR_CAP]
    jbe .ok
    mov r13d, [r12 + HARR_CAP]
    test r13d, r13d
    jnz .grow
    mov r13d, 8
.grow:
    cmp r13d, edx
    jae .alloc
    shl r13d, 1
    cmp r13d, 65536
    ja .fail
    jmp .grow
.alloc:
    imul r14, r13, VAL_SIZE
    cmp r14, 16384
    ja .use_mmap
    mov rdi, rbx
    mov rsi, r14
    call vm_arena_alloc
    test rax, rax
    jz .fail
    xor ecx, ecx
    jmp .copy
.use_mmap:
    mov rdi, rbx
    mov rsi, r14
    call vm_mmap_alloc
    test rax, rax
    jz .fail
    mov ecx, 2
.copy:
    push rax
    push rcx
    mov rdi, rax
    mov rsi, [r12 + HARR_DATA]
    mov eax, [r12 + HARR_LEN]
    imul rdx, rax, VAL_SIZE
    test rdx, rdx
    jz .no_cp
    call mem_copy
.no_cp:
    pop rcx
    pop rax
    mov [r12 + HARR_DATA], rax
    mov [r12 + HARR_CAP], r13d
    or ecx, 1
    mov [r12 + HARR_FLAGS], ecx
    mov [r12 + HARR_ALLOC_SZ], r14d
.ok:
    xor eax, eax
    jmp .ret
.fail:
    mov eax, -1
.ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_harr_push(rdi=vm, esi=arr_id, rdx=val_ptr) -> rax = new_len
vm_harr_push:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r13, rdx
    cmp esi, [rbx + VM_ARRS_CAP]
    jae .fail
    shl rsi, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r12, [r11 +  rsi]
    pop r11
    mov edx, [r12 + HARR_LEN]
    inc edx
    mov rdi, rbx
    mov rsi, r12
    call vm_harr_ensure
    test eax, eax
    js .fail
    mov eax, [r12 + HARR_LEN]
    imul rcx, rax, VAL_SIZE
    mov rdi, [r12 + HARR_DATA]
    add rdi, rcx
    mov rsi, r13
    call val_copy
    inc dword [r12 + HARR_LEN]
    mov eax, [r12 + HARR_LEN]
    pop r13
    pop r12
    pop rbx
    ret
.fail:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

; vm_harr_get(rdi=vm, esi=arr_id, rdx=idx, rcx=out_val)
vm_harr_get:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rcx
    mov rdi, r12
    call val_set_null
    cmp esi, [rbx + VM_ARRS_CAP]
    jae .done
    test rdx, rdx
    js .done
    shl rsi, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea rax, [r11 +  rsi]
    pop r11
    cmp edx, [rax + HARR_LEN]
    jae .done
    imul rcx, rdx, VAL_SIZE
    mov rsi, [rax + HARR_DATA]
    add rsi, rcx
    mov rdi, r12
    call val_copy
.done:
    pop r12
    pop rbx
    ret

; vm_harr_set(rdi=vm, esi=arr_id, rdx=idx, rcx=val_ptr)
vm_harr_set:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r13, rdx                ; idx
    mov r14, rcx                ; val_ptr
    cmp esi, [rbx + VM_ARRS_CAP]
    jae .done
    test r13, r13
    js .done
    cmp r13, 65535
    ja .done
    shl rsi, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r12, [r11 +  rsi]
    pop r11
    lea edx, [r13d + 1]
    mov rdi, rbx
    mov rsi, r12
    call vm_harr_ensure
    test eax, eax
    js .done
    ; Zero-init any gap elements between old len and idx
    mov eax, [r12 + HARR_LEN]
.gap:
    cmp eax, r13d
    jae .store
    imul rcx, rax, VAL_SIZE
    mov rdi, [r12 + HARR_DATA]
    add rdi, rcx
    push rax
    call val_set_null
    pop rax
    inc eax
    jmp .gap
.store:
    imul rcx, r13, VAL_SIZE
    mov rdi, [r12 + HARR_DATA]
    add rdi, rcx
    mov rsi, r14
    call val_copy
    lea eax, [r13d + 1]
    cmp eax, [r12 + HARR_LEN]
    jbe .done
    mov [r12 + HARR_LEN], eax
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_harr_pop(rdi=vm, esi=arr_id, rdx=out_val)
vm_harr_pop:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rdx
    mov rdi, r12
    call val_set_null
    cmp esi, [rbx + VM_ARRS_CAP]
    jae .done
    shl rsi, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea rax, [r11 +  rsi]
    pop r11
    mov ecx, [rax + HARR_LEN]
    test ecx, ecx
    jz .done
    dec ecx
    mov [rax + HARR_LEN], ecx
    imul rdx, rcx, VAL_SIZE
    mov rsi, [rax + HARR_DATA]
    add rsi, rdx
    mov rdi, r12
    call val_copy
.done:
    pop r12
    pop rbx
    ret

; vm_harr_join(rdi=vm, esi=arr_id, rdx=sep_ptr, rcx=sep_len, r8=out_ptr_ptr, r9=out_len_ptr)
vm_harr_join:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 4160               ; [rsp..4095]=join_buf, [rsp+4096..]=saved args/tmp
    mov rbx, rdi                ; vm
    mov [rsp + 4096], rdx       ; sep_ptr
    mov [rsp + 4104], rcx       ; sep_len
    mov [rsp + 4112], r8        ; out_ptr_ptr
    mov [rsp + 4120], r9        ; out_len_ptr
    xor r12, r12                ; out_pos

    cmp esi, [rbx + VM_ARRS_CAP]
    jae .fin
    shl rsi, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r13, [r11 +  rsi]
    pop r11
    xor r14d, r14d              ; i = 0
.loop:
    cmp r14d, [r13 + HARR_LEN]
    jae .fin
    test r14d, r14d
    jz .elem
    mov rdx, [rsp + 4104]
    lea rax, [r12 + rdx]
    cmp rax, 4090
    ja .fin
    lea rdi, [rsp + r12]
    mov rsi, [rsp + 4096]
    push rdx
    call mem_copy
    pop rdx
    add r12, rdx
.elem:
    imul rax, r14, VAL_SIZE
    mov rsi, [r13 + HARR_DATA]
    add rsi, rax
    cmp dword [rsi + VAL_TYPE], JVT_NULL
    je .next
    mov rdi, rbx
    lea rdx, [rsp + 4128]       ; ep
    lea rcx, [rsp + 4136]       ; el
    call val_to_str
    mov rdx, [rsp + 4136]
    mov rcx, 4094
    sub rcx, r12
    cmp rdx, rcx
    cmova rdx, rcx
    lea rdi, [rsp + r12]
    mov rsi, [rsp + 4128]
    push rdx
    call mem_copy
    pop rdx
    add r12, rdx
.next:
    inc r14d
    jmp .loop

.fin:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_arena_strdup
    mov r8, [rsp + 4112]
    mov r9, [rsp + 4120]
    mov [r8], rax
    mov [r9], r12
    add rsp, 4160
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; vm_promise_wrap(rdi=vm, rsi=val_ptr, rdx=out_val)
; Wraps any JsVal in a resolved Promise HOBJ (flattens if already a Promise).
vm_promise_wrap:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .make_new
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .make_new
    imul rcx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_PROMISE
    jz .make_new
    mov rdi, r13
    mov rsi, r12
    call val_copy
    jmp .ret
.make_new:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .fail
    mov ecx, eax
    imul rdx, rcx, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rdx + HOBJ_FLAGS], OBJF_PROMISE
    push rcx
    mov rdi, rbx
    mov esi, ecx
    lea rdx, [rel s_pv_key]
    mov ecx, 3
    mov r8, r12
    call vm_hobj_set
    pop rcx
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rcx
    mov qword [r13 + VAL_LEN], 0
    jmp .ret
.fail:
    mov rdi, r13
    call val_set_null
.ret:
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Lexer
; ============================================================================
is_ident_start:
    cmp al, '_'
    je .yes
    cmp al, '$'
    je .yes
    movzx ecx, al
    or ecx, 32
    cmp cl, 'a'
    jb .no
    cmp cl, 'z'
    ja .no
.yes:
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

is_ident_char:
    cmp al, '0'
    jb is_ident_start
    cmp al, '9'
    jbe .yes
    jmp is_ident_start
.yes:
    mov eax, 1
    ret

js_lex_next:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi

    ; Sticky timeout abort: once deadline expires, abort every JS token immediately!
    cmp dword [rel g_js_timed_out], 0
    jne .steps_hit
    inc dword [rbx + VM_STEPS]
    mov eax, VM_MAX_STEPS
    cmp qword [rel g_js_drain_deadline], 0
    je .steps_cmp
    mov eax, 250000000
.steps_cmp:
    cmp [rbx + VM_STEPS], eax
    ja .steps_hit
    ; Enforce wall-clock execution deadline inside long-running JS loops & nested callbacks
    ; using monotonic g_js_dl_ticks (never reset by per-callback VM_STEPS=0!)
    inc dword [rel g_js_dl_ticks]
    test dword [rel g_js_dl_ticks], 1023
    jnz .steps_ok
    mov rax, [rel g_js_drain_deadline]
    test rax, rax
    jz .steps_ok
    call sys_now_us
    xor edx, edx
    mov ecx, 1000
    div rcx
    cmp rax, [rel g_js_drain_deadline]
    jb .steps_ok
    mov dword [rel g_js_timed_out], 1
.steps_hit:
    mov rdi, rbx
    lea rsi, [rel err_steps]
    call vm_set_error
    mov dword [rbx + VM_TOK_KIND], TOK_EOF
    jmp .ret

.steps_ok:
    mov r12, [rbx + VM_SRC]
    mov r13, [rbx + VM_SRC_LEN]
    mov r14, [rbx + VM_POS]

.skip:
    cmp r14, r13
    jae .eof
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .skip_inc
    cmp al, '/'
    jne .tok_start
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .tok_start
    movzx edx, byte [r12 + rcx]
    cmp dl, '/'
    je .line_cmt
    cmp dl, '*'
    je .block_cmt
    jmp .tok_start

.skip_inc:
    inc r14
    jmp .skip

.line_cmt:
    add r14, 2
.lc_loop:
    cmp r14, r13
    jae .eof
    cmp byte [r12 + r14], 10
    je .skip_inc
    inc r14
    jmp .lc_loop

.block_cmt:
    add r14, 2
.bc_loop:
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .eof
    cmp byte [r12 + r14], '*'
    jne .bc_inc
    cmp byte [r12 + rcx], '/'
    jne .bc_inc
    add r14, 2
    jmp .skip
.bc_inc:
    inc r14
    jmp .bc_loop

.eof:
    mov [rbx + VM_POS], r14
    mov dword [rbx + VM_TOK_KIND], TOK_EOF
    mov qword [rbx + VM_TOK_PTR], 0
    mov qword [rbx + VM_TOK_LEN], 0
    jmp .ret

.tok_start:
    lea rax, [r12 + r14]
    mov [rbx + VM_TOK_PTR], rax
    mov qword [rbx + VM_TOK_LEN], 1
    movzx eax, byte [r12 + r14]

    cmp al, '"'
    je .lex_str
    cmp al, "'"
    je .lex_str
    cmp al, '`'
    je .lex_tmpl
    cmp al, '0'
    jb .chk_ident
    cmp al, '9'
    jbe .lex_num

.chk_ident:
    cmp al, '\'
    jne .chk_id_ascii
    lea rcx, [r14 + 5]
    cmp rcx, r13
    jae .chk_id_ascii
    cmp byte [r12 + r14 + 1], 'u'
    je .lex_ident
.chk_id_ascii:
    call is_ident_start
    test eax, eax
    jnz .lex_ident

    movzx eax, byte [r12 + r14]
    inc r14
    cmp al, '('
    je .t_lparen
    cmp al, ')'
    je .t_rparen
    cmp al, '{'
    je .t_lbrace
    cmp al, '}'
    je .t_rbrace
    cmp al, '['
    je .t_lbrack
    cmp al, ']'
    je .t_rbrack
    cmp al, ';'
    je .t_semi
    cmp al, ','
    je .t_comma
    cmp al, '.'
    je .t_dot
    cmp al, '?'
    je .t_qmark
    cmp al, ':'
    je .t_colon
    cmp al, '%'
    je .t_percent
    cmp al, '^'
    je .t_bxor
    cmp al, '~'
    je .t_bnot
    cmp al, '+'
    je .t_plus
    cmp al, '-'
    je .t_minus
    cmp al, '*'
    je .t_star
    cmp al, '/'
    je .t_slash
    cmp al, '!'
    je .t_bang
    cmp al, '='
    je .t_eq
    cmp al, '<'
    je .t_lt
    cmp al, '>'
    je .t_gt
    cmp al, '&'
    je .t_amp
    cmp al, '|'
    je .t_pipe
    mov [rbx + VM_POS], r14
    mov dword [rbx + VM_TOK_KIND], TOK_BAD
    jmp .ret

.t_lparen:  mov dword [rbx + VM_TOK_KIND], TOK_LPAREN
            jmp .save_pos
.t_rparen:  mov dword [rbx + VM_TOK_KIND], TOK_RPAREN
            jmp .save_pos
.t_lbrace:  mov dword [rbx + VM_TOK_KIND], TOK_LBRACE
            jmp .save_pos
.t_rbrace:  mov dword [rbx + VM_TOK_KIND], TOK_RBRACE
            jmp .save_pos
.t_lbrack:  mov dword [rbx + VM_TOK_KIND], TOK_LBRACK
            jmp .save_pos
.t_rbrack:  mov dword [rbx + VM_TOK_KIND], TOK_RBRACK
            jmp .save_pos
.t_semi:    mov dword [rbx + VM_TOK_KIND], TOK_SEMI
            jmp .save_pos
.t_comma:   mov dword [rbx + VM_TOK_KIND], TOK_COMMA
            jmp .save_pos
.t_dot:
    ; Check '...' (TOK_DOTDOTDOT) or leading-dot float '.5'
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .t_dot_chk_f
    cmp byte [r12 + r14], '.'
    jne .t_dot_chk_f
    cmp byte [r12 + rcx], '.'
    jne .t_dot_chk_f
    add r14, 2
    mov dword [rbx + VM_TOK_KIND], TOK_DOTDOTDOT
    jmp .save_pos
.t_dot_chk_f:
    cmp r14, r13
    jae .t_dot1
    movzx eax, byte [r12 + r14]
    sub eax, '0'
    cmp eax, 9
    ja .t_dot1
    dec r14                     ; back to '.'
    mov r15, r14
    jmp .flt_num
.t_dot1:
    mov dword [rbx + VM_TOK_KIND], TOK_DOT
    jmp .save_pos

.t_qmark:
    cmp r14, r13
    jae .t_qm1
    cmp byte [r12 + r14], '?'
    je .t_qq
    cmp byte [r12 + r14], '.'
    jne .t_qm1
    ; Don't treat ?.5 as optional chaining (that's ternary ? .5)
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .t_qdot
    movzx eax, byte [r12 + rcx]
    sub eax, '0'
    cmp eax, 9
    jbe .t_qm1
.t_qdot:
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_QDOT
    jmp .save_pos
.t_qq:
    inc r14
    cmp r14, r13
    jae .t_qq2
    cmp byte [r12 + r14], '='
    jne .t_qq2
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_QQ_EQ
    jmp .save_pos
.t_qq2:
    mov dword [rbx + VM_TOK_KIND], TOK_QQ
    jmp .save_pos
.t_qm1:
    mov dword [rbx + VM_TOK_KIND], TOK_QMARK
    jmp .save_pos
.t_colon:   mov dword [rbx + VM_TOK_KIND], TOK_COLON
            jmp .save_pos
.t_percent:
    cmp r14, r13
    jae .t_pct1
    cmp byte [r12 + r14], '='
    jne .t_pct1
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_MODEQ
    jmp .save_pos
.t_pct1:
    mov dword [rbx + VM_TOK_KIND], TOK_PERCENT
    jmp .save_pos
.t_bxor:
    cmp r14, r13
    jae .t_bxor1
    cmp byte [r12 + r14], '='
    jne .t_bxor1
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_XOREQ
    jmp .save_pos
.t_bxor1:
    mov dword [rbx + VM_TOK_KIND], TOK_BITXOR
    jmp .save_pos
.t_bnot:    mov dword [rbx + VM_TOK_KIND], TOK_BITNOT
            jmp .save_pos

.t_plus:
    cmp r14, r13
    jae .t_plus1
    cmp byte [r12 + r14], '+'
    je .t_pp
    cmp byte [r12 + r14], '='
    je .t_peq
.t_plus1:
    mov dword [rbx + VM_TOK_KIND], TOK_PLUS
    jmp .save_pos
.t_pp:
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_PLUSPLUS
    jmp .save_pos
.t_peq:
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_PLUSEQ
    jmp .save_pos

.t_minus:
    cmp r14, r13
    jae .t_minus1
    cmp byte [r12 + r14], '-'
    je .t_mm
    cmp byte [r12 + r14], '='
    je .t_meq
.t_minus1:
    mov dword [rbx + VM_TOK_KIND], TOK_MINUS
    jmp .save_pos
.t_mm:
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_MINUSMINUS
    jmp .save_pos
.t_meq:
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_MINUSEQ
    jmp .save_pos

.t_star:
    cmp r14, r13
    jae .t_star1
    cmp byte [r12 + r14], '*'
    je .t_pow
    cmp byte [r12 + r14], '='
    je .t_seq
.t_star1:
    mov dword [rbx + VM_TOK_KIND], TOK_STAR
    jmp .save_pos
.t_pow:
    inc r14
    cmp r14, r13
    jae .t_pow1
    cmp byte [r12 + r14], '='
    jne .t_pow1
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_POWEQ
    jmp .save_pos
.t_pow1:
    mov dword [rbx + VM_TOK_KIND], TOK_POW
    jmp .save_pos
.t_seq:
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_STAREQ
    jmp .save_pos

.t_slash:
    cmp dword [rbx + VM_CAN_REGEX], 0
    jne .lex_regex
    cmp r14, r13
    jae .t_slash1
    cmp byte [r12 + r14], '='
    je .t_sleq
.t_slash1:
    mov dword [rbx + VM_TOK_KIND], TOK_SLASH
    jmp .save_pos
.t_sleq:
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_SLASHEQ
    jmp .save_pos

.lex_regex:
    ; Scan /pattern/flags literal into VM_TOK_PTR, VM_TOK_LEN, VM_TOK_INT (flags bitmask)
    mov r15, r14                ; pattern start (right after opening '/')
    xor r8d, r8d                ; in_class = 0
.rx_scan:
    cmp r14, r13
    jae .rx_unterm
    movzx eax, byte [r12 + r14]
    cmp al, 10
    je .rx_unterm
    cmp al, '\'
    jne .rx_chk_cls
    add r14, 2
    cmp r14, r13
    ja .rx_unterm
    jmp .rx_scan
.rx_chk_cls:
    cmp al, '['
    jne .rx_chk_clse
    mov r8d, 1
    inc r14
    jmp .rx_scan
.rx_chk_clse:
    cmp al, ']'
    jne .rx_chk_end
    xor r8d, r8d
    inc r14
    jmp .rx_scan
.rx_chk_end:
    test r8d, r8d
    jnz .rx_next
    cmp al, '/'
    je .rx_found_end
.rx_next:
    inc r14
    jmp .rx_scan
.rx_found_end:
    lea rax, [r12 + r15]
    mov [rbx + VM_TOK_PTR], rax
    mov rax, r14
    sub rax, r15
    mov [rbx + VM_TOK_LEN], rax
    inc r14                     ; skip closing '/'
    xor r9d, r9d                ; flags bitmask: 1=i, 2=g, 4=m, 8=s, 16=y, 32=u
.rx_flags:
    cmp r14, r13
    jae .rx_done
    movzx eax, byte [r12 + r14]
    cmp al, 'i'
    je .rx_fi
    cmp al, 'g'
    je .rx_fg
    cmp al, 'm'
    je .rx_fm
    cmp al, 's'
    je .rx_fs
    cmp al, 'y'
    je .rx_fy
    cmp al, 'u'
    je .rx_fu
    cmp al, 'v'
    je .rx_fu
    cmp al, 'd'
    je .rx_fskip
    jmp .rx_done
.rx_fi:
    or r9d, 1
    inc r14
    jmp .rx_flags
.rx_fg:
    or r9d, 2
    inc r14
    jmp .rx_flags
.rx_fm:
    or r9d, 4
    inc r14
    jmp .rx_flags
.rx_fs:
    or r9d, 8
    inc r14
    jmp .rx_flags
.rx_fy:
    or r9d, 16
    inc r14
    jmp .rx_flags
.rx_fu:
    or r9d, 32
    inc r14
    jmp .rx_flags
.rx_fskip:
    inc r14
    jmp .rx_flags
.rx_done:
    mov [rbx + VM_TOK_INT], r9
    mov dword [rbx + VM_TOK_KIND], TOK_REGEX
    jmp .save_pos
.rx_unterm:
    mov [rbx + VM_POS], r14
    mov dword [rbx + VM_TOK_KIND], TOK_BAD
    jmp .ret

.t_bang:
    cmp r14, r13
    jae .t_bang1
    cmp byte [r12 + r14], '='
    jne .t_bang1
    inc r14
    cmp r14, r13
    jae .t_neq
    cmp byte [r12 + r14], '='
    jne .t_neq
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_SNEQ
    jmp .save_pos
.t_neq:
    mov dword [rbx + VM_TOK_KIND], TOK_NEQ
    jmp .save_pos
.t_bang1:
    mov dword [rbx + VM_TOK_KIND], TOK_BANG
    jmp .save_pos

.t_eq:
    cmp r14, r13
    jae .t_ass
    cmp byte [r12 + r14], '>'
    je .t_arrow
    cmp byte [r12 + r14], '='
    jne .t_ass
    inc r14
    cmp r14, r13
    jae .t_eq2
    cmp byte [r12 + r14], '='
    jne .t_eq2
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_SEQ
    jmp .save_pos
.t_eq2:
    mov dword [rbx + VM_TOK_KIND], TOK_EQ
    jmp .save_pos
.t_arrow:
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_ARROW
    jmp .save_pos
.t_ass:
    mov dword [rbx + VM_TOK_KIND], TOK_ASSIGN
    jmp .save_pos

.t_lt:
    cmp r14, r13
    jae .t_lt1
    cmp byte [r12 + r14], '<'
    je .t_shl
    cmp byte [r12 + r14], '='
    jne .t_lt1
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_LE
    jmp .save_pos
.t_shl:
    inc r14
    cmp r14, r13
    jae .t_shl1
    cmp byte [r12 + r14], '='
    jne .t_shl1
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_SHLEQ
    jmp .save_pos
.t_shl1:
    mov dword [rbx + VM_TOK_KIND], TOK_SHL
    jmp .save_pos
.t_lt1:
    mov dword [rbx + VM_TOK_KIND], TOK_LT
    jmp .save_pos

.t_gt:
    cmp r14, r13
    jae .t_gt1
    cmp byte [r12 + r14], '>'
    je .t_gt_sh
    cmp byte [r12 + r14], '='
    jne .t_gt1
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_GE
    jmp .save_pos
.t_gt_sh:
    inc r14
    cmp r14, r13
    jae .t_sar
    cmp byte [r12 + r14], '>'
    je .t_shr_chk
    cmp byte [r12 + r14], '='
    jne .t_sar
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_SAREQ
    jmp .save_pos
.t_shr_chk:
    inc r14
    cmp r14, r13
    jae .t_shr1
    cmp byte [r12 + r14], '='
    jne .t_shr1
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_SHREQ
    jmp .save_pos
.t_shr1:
    mov dword [rbx + VM_TOK_KIND], TOK_SHR
    jmp .save_pos
.t_sar:
    mov dword [rbx + VM_TOK_KIND], TOK_SAR
    jmp .save_pos
.t_gt1:
    mov dword [rbx + VM_TOK_KIND], TOK_GT
    jmp .save_pos

.t_amp:
    cmp r14, r13
    jae .t_band
    cmp byte [r12 + r14], '&'
    je .t_land
    cmp byte [r12 + r14], '='
    jne .t_band
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_ANDEQ
    jmp .save_pos
.t_land:
    inc r14
    cmp r14, r13
    jae .t_land1
    cmp byte [r12 + r14], '='
    jne .t_land1
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_LAND_EQ
    jmp .save_pos
.t_land1:
    mov dword [rbx + VM_TOK_KIND], TOK_AND
    jmp .save_pos
.t_band:
    mov dword [rbx + VM_TOK_KIND], TOK_BITAND
    jmp .save_pos

.t_pipe:
    cmp r14, r13
    jae .t_bor
    cmp byte [r12 + r14], '|'
    je .t_lor
    cmp byte [r12 + r14], '='
    jne .t_bor
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_OREQ
    jmp .save_pos
.t_lor:
    inc r14
    cmp r14, r13
    jae .t_lor1
    cmp byte [r12 + r14], '='
    jne .t_lor1
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_LOR_EQ
    jmp .save_pos
.t_lor1:
    mov dword [rbx + VM_TOK_KIND], TOK_OR
    jmp .save_pos
.t_bor:
    mov dword [rbx + VM_TOK_KIND], TOK_BITOR
    jmp .save_pos

.lex_tmpl:
    ; Scan template literal `...${...}...` into raw slice TOK_TMPL
    inc r14                     ; skip opening '`'
    mov r15, r14
    xor r8d, r8d                ; ${...} brace depth
.tm_l:
    cmp r14, r13
    jae .str_unterm
    movzx eax, byte [r12 + r14]
    cmp al, '\'
    jne .tm_c1
    add r14, 2
    jmp .tm_l
.tm_c1:
    test r8d, r8d
    jnz .tm_in_expr
    cmp al, '`'
    je .tm_end
    cmp al, '$'
    jne .tm_inc
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .tm_inc
    cmp byte [r12 + rcx], '{'
    jne .tm_inc
    inc r8d
    add r14, 2
    jmp .tm_l
.tm_in_expr:
    cmp al, '{'
    jne .tm_rb
    inc r8d
    jmp .tm_inc
.tm_rb:
    cmp al, '}'
    jne .tm_inc
    dec r8d
.tm_inc:
    inc r14
    jmp .tm_l
.tm_end:
    lea rax, [r12 + r15]
    mov [rbx + VM_TOK_PTR], rax
    mov rax, r14
    sub rax, r15
    mov [rbx + VM_TOK_LEN], rax
    inc r14                     ; skip closing '`'
    mov dword [rbx + VM_TOK_KIND], TOK_TMPL
    jmp .save_pos

.lex_num:
    mov r15, r14
    cmp byte [r12 + r14], '0'
    jne .dec_num
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .dec_num
    movzx eax, byte [r12 + rcx]
    cmp al, 'x'
    je .hex_num
    cmp al, 'X'
    je .hex_num
    cmp al, 'b'
    je .bin_num
    cmp al, 'B'
    je .bin_num
    cmp al, 'o'
    je .oct_num
    cmp al, 'O'
    je .oct_num
.dec_num:
    xor rax, rax
.dn_loop:
    cmp r14, r13
    jae .num_done
    movzx ecx, byte [r12 + r14]
    cmp cl, '_'
    jne .dn_c1
    inc r14
    jmp .dn_loop
.dn_c1:
    cmp cl, '.'
    je .flt_num
    cmp cl, 'e'
    je .flt_num
    cmp cl, 'E'
    je .flt_num
    cmp cl, 'n'
    je .bigint_num
    sub ecx, '0'
    cmp ecx, 9
    ja .num_done
    imul rax, 10
    add rax, rcx
    inc r14
    jmp .dn_loop

.bin_num:
    add r14, 2
    xor rax, rax
.bn_l:
    cmp r14, r13
    jae .num_done
    movzx ecx, byte [r12 + r14]
    cmp cl, '_'
    je .bn_sk
    cmp cl, 'n'
    je .bigint_num
    sub ecx, '0'
    cmp ecx, 1
    ja .num_done
    shl rax, 1
    or rax, rcx
.bn_sk:
    inc r14
    jmp .bn_l

.oct_num:
    add r14, 2
    xor rax, rax
.on_l:
    cmp r14, r13
    jae .num_done
    movzx ecx, byte [r12 + r14]
    cmp cl, '_'
    je .on_sk
    cmp cl, 'n'
    je .bigint_num
    sub ecx, '0'
    cmp ecx, 7
    ja .num_done
    shl rax, 3
    or rax, rcx
.on_sk:
    inc r14
    jmp .on_l

.bigint_num:
    inc r14                     ; consume 'n'
    mov [rbx + VM_TOK_INT], rax
    mov dword [rbx + VM_TOK_KIND], TOK_BIGINT
    mov rax, r14
    sub rax, r15
    mov [rbx + VM_TOK_LEN], rax
    jmp .save_pos

.flt_num:
    lea rdi, [r12 + r15]
    mov rsi, r13
    sub rsi, r15
    lea rdx, [rbx + VM_TOK_INT]
    call str_to_f64
    lea r14, [r15 + rax]
    mov [rbx + VM_TOK_LEN], rax
    mov dword [rbx + VM_TOK_KIND], TOK_FLOAT
    jmp .save_pos

.hex_num:
    add r14, 2
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    lea rdx, [rbx + VM_TOK_INT]
    call hex_to_u64
    add r14, rax
    cmp r14, r13
    jae .hex_int
    cmp byte [r12 + r14], 'n'
    jne .hex_int
    inc r14
    mov dword [rbx + VM_TOK_KIND], TOK_BIGINT
    jmp .hex_len
.hex_int:
    mov dword [rbx + VM_TOK_KIND], TOK_INT
.hex_len:
    mov rax, r14
    sub rax, r15
    mov [rbx + VM_TOK_LEN], rax
    jmp .save_pos

.num_done:
    mov [rbx + VM_TOK_INT], rax
    mov dword [rbx + VM_TOK_KIND], TOK_INT
    mov rax, r14
    sub rax, r15
    mov [rbx + VM_TOK_LEN], rax
    jmp .save_pos

.lex_str:
    mov r15b, al                ; quote char
    inc r14
    mov rdx, r14                ; start of string body in VM_SRC
    ; Zero-copy fast path: scan for closing quote without escapes (or skip escapes entirely when VM_SKIPPING != 0!)
.str_fast:
    cmp r14, r13
    jae .str_unterm
    movzx eax, byte [r12 + r14]
    inc r14
    cmp al, r15b
    je .str_fast_ok
    cmp al, '\'
    jne .str_fast
    cmp dword [rbx + VM_SKIPPING], 0
    je .str_slow_init
    ; Skipping mode: consume escaped char without allocating arena bytes
    cmp r14, r13
    jae .str_unterm
    inc r14
    jmp .str_fast
.str_fast_ok:
    lea rax, [r12 + rdx]
    mov [rbx + VM_TOK_PTR], rax
    mov rax, r14
    dec rax
    sub rax, rdx
    mov [rbx + VM_TOK_LEN], rax
    mov dword [rbx + VM_TOK_KIND], TOK_STR
    jmp .save_pos
.str_slow_init:
    mov r14, rdx                ; rewind to string start for escape-decoding copy
    mov eax, [rbx + VM_ARENA_USED]
    add eax, 7
    and eax, ~7
    mov r8, [rbx + VM_ARENA_PTR]
    add r8, rax                 ; dst start
    xor r9, r9                  ; out_len
    mov r10, VM_ARENA_CAP
    sub r10, rax
    cmp r10, 2
    jb .str_oom
    dec r10
.str_loop:
    cmp r14, r13
    jae .str_unterm
    movzx eax, byte [r12 + r14]
    inc r14
    cmp al, r15b
    je .str_done
    cmp al, '\'
    jne .str_emit
    cmp r14, r13
    jae .str_unterm
    movzx eax, byte [r12 + r14]
    inc r14
    cmp al, 'n'
    jne .esc_t
    mov al, 10
    jmp .str_emit
.esc_t:
    cmp al, 't'
    jne .esc_r
    mov al, 9
    jmp .str_emit
.esc_r:
    cmp al, 'r'
    jne .esc_0
    mov al, 13
    jmp .str_emit
.esc_0:
    cmp al, '0'
    jne .esc_x
    xor eax, eax
    jmp .str_emit
.esc_x:
    cmp al, 'x'
    jne .esc_u
    lea rcx, [r14 + 2]
    cmp rcx, r13
    ja .str_emit
    push r8
    push r9
    push r10
    sub rsp, 16
    lea rdi, [r12 + r14]
    mov esi, 2
    mov rdx, rsp
    call hex_to_u64
    mov rax, [rsp]
    add rsp, 16
    pop r10
    pop r9
    pop r8
    add r14, 2
    jmp .str_emit
.esc_u:
    cmp al, 'u'
    jne .esc_nlc
    lea rcx, [r14 + 4]
    cmp rcx, r13
    ja .str_emit
    push r8
    push r9
    push r10
    sub rsp, 16
    lea rdi, [r12 + r14]
    mov esi, 4
    mov rdx, rsp
    call hex_to_u64
    mov rax, [rsp]
    add rsp, 16
    pop r10
    pop r9
    pop r8
    add r14, 4
    jmp .str_emit
.esc_nlc:
    cmp al, 10
    je .str_loop
.str_emit:
    cmp r9, r10
    jae .str_loop
    mov [r8 + r9], al
    inc r9
    jmp .str_loop
.str_done:
    mov byte [r8 + r9], 0
    mov rax, r8
    sub rax, [rbx + VM_ARENA_PTR]
    lea rax, [rax + r9 + 1]
    mov [rbx + VM_ARENA_USED], eax
    mov [rbx + VM_TOK_PTR], r8
    mov [rbx + VM_TOK_LEN], r9
    mov dword [rbx + VM_TOK_KIND], TOK_STR
    jmp .save_pos
.str_unterm:
    mov [rbx + VM_POS], r14
    mov dword [rbx + VM_TOK_KIND], TOK_BAD
    jmp .ret
.str_oom:
    mov rdi, rbx
    lea rsi, [rel err_oom]
    call vm_set_error
    mov dword [rbx + VM_TOK_KIND], TOK_EOF
    jmp .ret

.lex_ident:
    mov r15, r14
.id_loop:
    cmp r14, r13
    jae .id_done
    movzx eax, byte [r12 + r14]
    cmp al, '\'
    jne .id_ch
    lea rcx, [r14 + 5]
    cmp rcx, r13
    jae .id_done
    cmp byte [r12 + r14 + 1], 'u'
    jne .id_done
    add r14, 6
    jmp .id_loop
.id_ch:
    call is_ident_char
    test eax, eax
    jz .id_done
    inc r14
    jmp .id_loop
.id_done:
    mov r8, r14
    sub r8, r15
    mov [rbx + VM_TOK_LEN], r8
    mov [rbx + VM_POS], r14

    xor ecx, ecx
    lea r9, [rel kw_table]
.kw_loop:
    cmp ecx, KW_COUNT
    jae .is_ident
    mov rax, rcx
    shl rax, 4
    mov edx, [r9 + rax + 8]
    cmp rdx, r8
    jne .kw_next
    push rcx
    push r8
    push r9
    lea rdi, [r12 + r15]
    mov rsi, r8
    mov rdx, [r9 + rax]
    mov rcx, r8
    call str_eq
    pop r9
    pop r8
    pop rcx
    test eax, eax
    jnz .kw_hit
.kw_next:
    inc ecx
    jmp .kw_loop
.kw_hit:
    mov rax, rcx
    shl rax, 4
    mov eax, [r9 + rax + 12]
    mov [rbx + VM_TOK_KIND], eax
    jmp .ret

.is_ident:
    mov dword [rbx + VM_TOK_KIND], TOK_IDENT
    jmp .ret

.save_pos:
    mov [rbx + VM_POS], r14
.ret:
    ; Update VM_CAN_REGEX based on emitted token kind
    mov eax, [rbx + VM_TOK_KIND]
    mov dword [rbx + VM_CAN_REGEX], 1
    cmp eax, TOK_INT
    je .no_rx
    cmp eax, TOK_FLOAT
    je .no_rx
    cmp eax, TOK_STR
    je .no_rx
    cmp eax, TOK_IDENT
    je .no_rx
    cmp eax, TOK_RPAREN
    je .no_rx
    cmp eax, TOK_RBRACK
    je .no_rx
    cmp eax, TOK_RBRACE
    je .no_rx
    cmp eax, TOK_PLUSPLUS
    je .no_rx
    cmp eax, TOK_MINUSMINUS
    je .no_rx
    cmp eax, TOK_REGEX
    je .no_rx
    cmp eax, TOK_BIGINT
    je .no_rx
    cmp eax, TOK_TMPL
    je .no_rx
    cmp eax, KW_TRUE
    je .no_rx
    cmp eax, KW_FALSE
    je .no_rx
    cmp eax, KW_NULL
    je .no_rx
    cmp eax, KW_UNDEFINED
    je .no_rx
    cmp eax, KW_THIS
    jne .ret_pop
.no_rx:
    mov dword [rbx + VM_CAN_REGEX], 0
.ret_pop:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

js_expect:
    cmp dword [rdi + VM_ERROR], 0
    jne .err_ret
    cmp [rdi + VM_TOK_KIND], esi
    jne .bad
    call js_lex_next
    mov eax, 1
    ret
.bad:
    lea rsi, [rel err_unexpected]
    call vm_set_error
.err_ret:
    xor eax, eax
    ret

; ============================================================================
; Source Scanners: vm_scan_brace & vm_scan_arrow_expr
; ============================================================================

; vm_scan_brace(rdi=vm) -> rax = byte index of matching '}' (or -1)
; Assumes VM_TOK_KIND == TOK_LBRACE, so VM_POS is right after '{'.
; Full JS lexical brace scanner: handles strings, comments, regex literals
; (with [...] char classes & \/ escapes), and template literals (`...${...}`).
vm_scan_brace:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 72                 ; [rsp..63]=tmpl brace depth stack (16 dwords), [rsp+64]=tmpl_sp
    mov dword [rsp + 64], 0
    mov r8, [rdi + VM_SRC]
    mov r9, [rdi + VM_SRC_LEN]
    mov rax, [rdi + VM_POS]
    mov ecx, 1                  ; brace depth
    mov r11d, 1                 ; can_regex = 1
.loop:
    cmp rax, r9
    jae .fail
    movzx edx, byte [r8 + rax]
    cmp dl, ' '
    jbe .ws
    cmp dl, '"'
    je .str
    cmp dl, "'"
    je .str
    cmp dl, '`'
    je .tmpl_start
    cmp dl, '/'
    je .slash
    cmp dl, '{'
    je .lbrace
    cmp dl, '}'
    je .rbrace
    cmp dl, ')'
    je .no_rx_inc
    cmp dl, ']'
    je .no_rx_inc
    ; Identifier / keyword start?
    cmp dl, '_'
    je .ident
    cmp dl, '$'
    je .ident
    mov r10d, edx
    or r10d, 32
    sub r10d, 'a'
    cmp r10d, 25
    jbe .ident
    ; Number start?
    lea r10d, [edx - '0']
    cmp r10d, 9
    jbe .num
    ; ++ / -- leave can_regex=0 (postfix); single + / - or any other punct -> can_regex=1
    cmp dl, '+'
    je .chk_pp
    cmp dl, '-'
    je .chk_pp
    mov r11d, 1
    inc rax
    jmp .loop
.chk_pp:
    lea r10, [rax + 1]
    cmp r10, r9
    jae .rx_inc
    cmp [r8 + r10], dl
    jne .rx_inc
    add rax, 2
    jmp .loop
.ws:
    inc rax
    jmp .loop
.rx_inc:
    mov r11d, 1
    inc rax
    jmp .loop
.no_rx_inc:
    xor r11d, r11d
    inc rax
    jmp .loop
.lbrace:
    inc ecx
    mov r11d, 1
    inc rax
    jmp .loop
.rbrace:
    dec ecx
    jz .found
    ; Check if closing a template literal ${...}
    mov r10d, [rsp + 64]
    test r10d, r10d
    jz .rb_norm
    dec r10d
    cmp [rsp + r10*4], ecx
    jne .rb_norm
    mov [rsp + 64], r10d
    inc rax
    jmp .tmpl_body
.rb_norm:
    mov r11d, 1
    inc rax
    jmp .loop
.str:
    mov r10b, dl
    inc rax
.str_l:
    cmp rax, r9
    jae .fail
    movzx edx, byte [r8 + rax]
    inc rax
    cmp dl, '\'
    jne .str_q
    inc rax
    jmp .str_l
.str_q:
    cmp dl, r10b
    jne .str_l
    xor r11d, r11d
    jmp .loop
.tmpl_start:
    inc rax
.tmpl_body:
    cmp rax, r9
    jae .fail
    movzx edx, byte [r8 + rax]
    inc rax
    cmp dl, '\'
    jne .tb_chk_end
    inc rax
    jmp .tmpl_body
.tb_chk_end:
    cmp dl, '`'
    jne .tb_chk_expr
    xor r11d, r11d
    jmp .loop
.tb_chk_expr:
    cmp dl, '$'
    jne .tmpl_body
    cmp rax, r9
    jae .fail
    cmp byte [r8 + rax], '{'
    jne .tmpl_body
    inc rax
    mov r10d, [rsp + 64]
    cmp r10d, 16
    jae .tb_no_push
    mov [rsp + r10*4], ecx
    inc r10d
    mov [rsp + 64], r10d
.tb_no_push:
    inc ecx
    mov r11d, 1
    jmp .loop
.slash:
    lea r10, [rax + 1]
    cmp r10, r9
    jae .rx_inc
    cmp byte [r8 + r10], '/'
    je .lcmt
    cmp byte [r8 + r10], '*'
    je .bcmt
    test r11d, r11d
    jz .rx_inc
    ; Regex literal scan (with [...] character class and \/ escape)
    mov r12, rax                ; save '/' pos in case it wasn't a regex
    inc rax
    xor r13d, r13d              ; in_class = 0
.rx_l:
    cmp rax, r9
    jae .rx_abort
    movzx edx, byte [r8 + rax]
    cmp dl, 10
    je .rx_abort
    cmp dl, 13
    je .rx_abort
    inc rax
    cmp dl, '\'
    jne .rx_chk_cls
    cmp rax, r9
    jae .rx_abort
    inc rax
    jmp .rx_l
.rx_chk_cls:
    test r13d, r13d
    jnz .rx_in_cls
    cmp dl, '['
    jne .rx_chk_end
    mov r13d, 1
    jmp .rx_l
.rx_in_cls:
    cmp dl, ']'
    jne .rx_l
    xor r13d, r13d
    jmp .rx_l
.rx_chk_end:
    cmp dl, '/'
    jne .rx_l
    ; Consume optional regex flags [a-zA-Z]
.rx_fl:
    cmp rax, r9
    jae .rx_done
    movzx edx, byte [r8 + rax]
    or edx, 32
    sub edx, 'a'
    cmp edx, 25
    ja .rx_done
    inc rax
    jmp .rx_fl
.rx_done:
    xor r11d, r11d
    jmp .loop
.rx_abort:
    lea rax, [r12 + 1]
    mov r11d, 1
    jmp .loop
.lcmt:
    add rax, 2
.lcl:
    cmp rax, r9
    jae .loop
    cmp byte [r8 + rax], 10
    je .ws
    inc rax
    jmp .lcl
.bcmt:
    add rax, 2
.bcl:
    lea r10, [rax + 1]
    cmp r10, r9
    jae .fail
    cmp byte [r8 + rax], '*'
    jne .bci
    cmp byte [r8 + r10], '/'
    jne .bci
    add rax, 2
    jmp .loop
.bci:
    inc rax
    jmp .bcl
.num:
    inc rax
.num_l:
    cmp rax, r9
    jae .num_done
    movzx edx, byte [r8 + rax]
    cmp dl, '.'
    je .num_i
    cmp dl, '_'
    je .num_i
    lea r10d, [edx - '0']
    cmp r10d, 9
    jbe .num_i
    or edx, 32
    sub edx, 'a'
    cmp edx, 25
    ja .num_done
.num_i:
    inc rax
    jmp .num_l
.num_done:
    xor r11d, r11d
    jmp .loop
.ident:
    mov r12, rax                ; start of ident
    inc rax
.id_l:
    cmp rax, r9
    jae .id_done
    movzx edx, byte [r8 + rax]
    cmp dl, '_'
    je .id_i
    cmp dl, '$'
    je .id_i
    lea r10d, [edx - '0']
    cmp r10d, 9
    jbe .id_i
    or edx, 32
    sub edx, 'a'
    cmp edx, 25
    ja .id_done
.id_i:
    inc rax
    jmp .id_l
.id_done:
    ; Check if keyword allows regex after it (return/throw/case/typeof/void/delete/in/instanceof/new/of/else/do/yield/await)
    mov r13, rax
    sub r13, r12                ; ident len
    xor r11d, r11d
    cmp r13, 2
    je .kw2
    cmp r13, 3
    je .kw3
    cmp r13, 4
    je .kw4
    cmp r13, 5
    je .kw5
    cmp r13, 6
    je .kw6
    cmp r13, 10
    je .kw10
    jmp .loop
.kw2:
    movzx r14d, word [r8 + r12]
    cmp r14w, 'in'
    je .kw_rx
    cmp r14w, 'of'
    je .kw_rx
    cmp r14w, 'do'
    je .kw_rx
    jmp .loop
.kw3:
    cmp word [r8 + r12], 'ne'
    jne .loop
    cmp byte [r8 + r12 + 2], 'w'
    je .kw_rx
    jmp .loop
.kw4:
    mov r14d, [r8 + r12]
    cmp r14d, 'case'
    je .kw_rx
    cmp r14d, 'void'
    je .kw_rx
    cmp r14d, 'else'
    je .kw_rx
    jmp .loop
.kw5:
    mov r14d, [r8 + r12]
    cmp r14d, 'thro'
    jne .kw5_y
    cmp byte [r8 + r12 + 4], 'w'
    je .kw_rx
    jmp .loop
.kw5_y:
    cmp r14d, 'yiel'
    jne .kw5_a
    cmp byte [r8 + r12 + 4], 'd'
    je .kw_rx
    jmp .loop
.kw5_a:
    cmp r14d, 'awai'
    jne .loop
    cmp byte [r8 + r12 + 4], 't'
    je .kw_rx
    jmp .loop
.kw6:
    mov r14d, [r8 + r12]
    cmp r14d, 'retu'
    jne .kw6_t
    cmp word [r8 + r12 + 4], 'rn'
    je .kw_rx
    jmp .loop
.kw6_t:
    cmp r14d, 'type'
    jne .kw6_d
    cmp word [r8 + r12 + 4], 'of'
    je .kw_rx
    jmp .loop
.kw6_d:
    cmp r14d, 'dele'
    jne .loop
    cmp word [r8 + r12 + 4], 'te'
    je .kw_rx
    jmp .loop
.kw10:
    cmp dword [r8 + r12], 'inst'
    jne .loop
    cmp dword [r8 + r12 + 4], 'ance'
    jne .loop
    cmp word [r8 + r12 + 8], 'of'
    jne .loop
.kw_rx:
    mov r11d, 1
    jmp .loop
.found:
    add rsp, 72
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.fail:
    mov rax, -1
    add rsp, 72
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_scan_arrow_expr(rdi=vm, rsi=start_pos) -> rax = end_pos
; Scans single-expression arrow body until unnested ',', ')', ']', '}', ';', ':' (outside ternary), or EOF.
vm_scan_arrow_expr:
    mov r8, [rdi + VM_SRC]
    mov r9, [rdi + VM_SRC_LEN]
    mov rax, rsi
    xor ecx, ecx                ; nesting depth ((), [], {})
    xor r11d, r11d              ; ternary '?' depth at nesting 0
.loop:
    cmp rax, r9
    jae .done
    movzx edx, byte [r8 + rax]
    cmp dl, '"'
    je .str
    cmp dl, "'"
    je .str
    cmp dl, '`'
    je .str
    cmp dl, '/'
    je .chk_cmt
    cmp dl, '('
    je .open
    cmp dl, '['
    je .open
    cmp dl, '{'
    je .open
    cmp dl, ')'
    je .close
    cmp dl, ']'
    je .close
    cmp dl, '}'
    je .close
    test ecx, ecx
    jnz .inc
    cmp dl, '?'
    je .qmark
    cmp dl, ':'
    je .colon
    cmp dl, ','
    je .done
    cmp dl, ';'
    je .done
    jmp .inc
.qmark:
    lea r10, [rax + 1]
    cmp r10, r9
    jae .inc
    movzx edx, byte [r8 + r10]
    cmp dl, '?'
    je .q_skip2                 ; '??' nullish coalescing
    cmp dl, '.'
    je .q_skip2                 ; '?.' optional chaining
    inc r11d
    jmp .inc
.q_skip2:
    add rax, 2
    jmp .loop
.colon:
    test r11d, r11d
    jz .done                    ; unnested ':' terminates arrow inside outer ternary!
    dec r11d
    jmp .inc
.chk_cmt:
    lea r10, [rax + 1]
    cmp r10, r9
    jae .inc
    cmp byte [r8 + r10], '/'
    je .lcmt
    cmp byte [r8 + r10], '*'
    je .bcmt
    jmp .inc
.lcmt:
    add rax, 2
.lcl:
    cmp rax, r9
    jae .done
    cmp byte [r8 + rax], 10
    je .inc
    inc rax
    jmp .lcl
.bcmt:
    add rax, 2
.bcl:
    lea r10, [rax + 1]
    cmp r10, r9
    jae .done
    cmp byte [r8 + rax], '*'
    jne .bci
    cmp byte [r8 + r10], '/'
    jne .bci
    add rax, 2
    jmp .loop
.bci:
    inc rax
    jmp .bcl
.open:
    inc ecx
    inc rax
    jmp .loop
.close:
    test ecx, ecx
    jz .done
    dec ecx
    inc rax
    jmp .loop
.str:
    mov r10b, dl
    inc rax
.str_l:
    cmp rax, r9
    jae .done
    movzx edx, byte [r8 + rax]
    inc rax
    cmp dl, '\'
    jne .str_q
    inc rax
    jmp .str_l
.str_q:
    cmp dl, r10b
    jne .str_l
    jmp .loop
.inc:
    inc rax
    jmp .loop
.done:
    ret

; ============================================================================
; Shared Lexical Scope Chain & Function Hoisting Engine
; ============================================================================

; vm_scope_new(rdi=vm, esi=parent_id, edx=is_fn_scope) -> eax = scope_id (or 0 on overflow)
vm_scope_new:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov eax, [rbx + VM_SCOPE_COUNT]
    cmp eax, VM_MAX_SCOPES
    jae .full
    inc dword [rbx + VM_SCOPE_COUNT]
    mov ecx, eax
    shl rcx, 5
    lea rdx, [rbx + VM_SCOPES_OFF + rcx]
    mov [rdx + SCP_PARENT], r12d
    mov dword [rdx + SCP_COUNT], 0
    mov dword [rdx + SCP_CAP], 0
    mov eax, 1
    test r13d, r13d
    jz .nf
    or eax, 2
.nf:
    mov [rdx + SCP_FLAGS], eax
    mov qword [rdx + SCP_VARS_PTR], 0
    mov qword [rdx + SCP_HASH_PTR], 0
    mov eax, [rbx + VM_SCOPE_COUNT]
    dec eax
    pop r13
    pop r12
    pop rbx
    ret
.full:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

; Internal: vm_scope_ensure(rdi=vm, rsi=scope_ptr, edx=need) -> eax = 0 ok, -1 err
vm_scope_ensure:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    cmp edx, [r12 + SCP_CAP]
    jbe .ok
    mov r13d, [r12 + SCP_CAP]
    test r13d, r13d
    jnz .dbl
    mov r13d, 2
    jmp .alloc
.dbl:
    shl r13d, 1
    cmp r13d, 65536
    jbe .alloc
    mov r13d, 65536
    cmp edx, 65536
    ja .fail
.alloc:
    mov rsi, r13
    shl rsi, 6                  ; * VAR_SIZE (64)
    mov rdi, rbx
    call vm_arena_alloc
    test rax, rax
    jz .fail
    push rax
    mov ecx, [r12 + SCP_COUNT]
    test ecx, ecx
    jz .no_cp
    mov rdi, rax
    mov rsi, [r12 + SCP_VARS_PTR]
    mov rdx, rcx
    shl rdx, 6
    call mem_copy
.no_cp:
    pop rax
    mov [r12 + SCP_VARS_PTR], rax
    mov [r12 + SCP_CAP], r13d
.ok:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret
.fail:
    mov eax, -1
    pop r13
    pop r12
    pop rbx
    ret

; Internal: vm_hash_str32(rdi=ptr, rsi=len) -> eax = 32-bit FNV-1a hash
vm_hash_str32:
    mov eax, 2166136261
    xor ecx, ecx
.hs_l:
    cmp rcx, rsi
    jae .hs_d
    movzx edx, byte [rdi + rcx]
    xor eax, edx
    imul eax, 16777619
    inc rcx
    jmp .hs_l
.hs_d:
    mov edx, eax
    shr edx, 16
    xor eax, edx
    ret

; Internal: vm_scope_hash_insert(rdi=ht, rsi=vars_ptr, edx=var_idx)
vm_scope_hash_insert:
    push rbx
    push r12
    push r13
    mov rbx, rdi                ; ht
    mov r12, rsi                ; vars_ptr
    mov r13d, edx               ; var_idx
    mov rax, r13
    shl rax, 6
    lea r8, [r12 + rax]
    mov esi, [r8 + VAR_NAME_LEN]
    lea rdi, [r8 + VAR_NAME]
    cmp esi, 31
    jbe .hi_in
    mov rdi, [r8 + VAR_NAME]
.hi_in:
    call vm_hash_str32
    mov ecx, [rbx]              ; mask
    and eax, ecx
.hi_probe:
    cmp dword [rbx + 8 + rax * 4], 0
    je .hi_put
    inc eax
    and eax, ecx
    jmp .hi_probe
.hi_put:
    lea edx, [r13d + 1]
    mov [rbx + 8 + rax * 4], edx
    pop r13
    pop r12
    pop rbx
    ret

; Internal: vm_scope_hash_ensure(rdi=vm, rsi=scope_ptr)
; Lazily builds/doubles an open-addressed hash table on any scope with >= 24 vars!
vm_scope_hash_ensure:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi                ; vm
    mov r12, rsi                ; scope_ptr
    mov r13d, [r12 + SCP_COUNT]
    mov r14, [r12 + SCP_HASH_PTR]
    test r14, r14
    jnz .he_have
    cmp r13d, 24
    jb .he_done
    mov ecx, 128                ; initial 128 slots (512 B)
    jmp .he_rebuild
.he_have:
    ; Double when count * 2 >= mask (load factor > 50%)
    mov eax, r13d
    shl eax, 1
    cmp eax, [r14]
    jae .he_grow
    ; Just insert newest var (SCP_COUNT - 1)
    mov rdi, r14
    mov rsi, [r12 + SCP_VARS_PTR]
    lea edx, [r13d - 1]
    call vm_scope_hash_insert
    jmp .he_done
.he_grow:
    mov ecx, [r14]
    inc ecx
    shl ecx, 1
    cmp ecx, 262144
    ja .he_done
.he_rebuild:
    push rcx                    ; new_cap
    mov rdi, rbx
    lea rsi, [rcx * 4 + 8]
    call vm_arena_alloc
    pop rcx
    test rax, rax
    jz .he_done
    dec ecx
    mov [rax], ecx              ; mask = new_cap - 1
    mov [r12 + SCP_HASH_PTR], rax
    mov r14, rax
    xor ecx, ecx
.he_rl:
    cmp ecx, r13d
    jae .he_done
    push rcx
    mov rdi, r14
    mov rsi, [r12 + SCP_VARS_PTR]
    mov edx, ecx
    call vm_scope_hash_insert
    pop rcx
    inc ecx
    jmp .he_rl
.he_done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_find_var(rdi=vm, rsi=name, rdx=len) -> rax = JsVar* or 0 (walks lexical scope chain!)
vm_find_var:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14d, [rbx + VM_CUR_SCOPE]
    mov r15d, 64                ; max lexical chain depth
.scope_l:
    test r14d, r14d
    js .not_found
    cmp r14d, VM_MAX_SCOPES
    jae .not_found
    mov rax, r14
    shl rax, 5
    lea r8, [rbx + VM_SCOPES_OFF + rax]
    mov ecx, [r8 + SCP_COUNT]
    mov r9, [r8 + SCP_VARS_PTR]
    ; O(1) open-addressed hash lookup for ANY scope with SCP_HASH_PTR != 0!
    mov r11, [r8 + SCP_HASH_PTR]
    test r11, r11
    jz .var_l
    push r8
    push r9
    push r11
    mov rdi, r12
    mov rsi, r13
    call vm_hash_str32
    pop r11
    pop r9
    pop r8
    mov edx, [r11]              ; mask
    and eax, edx                ; slot = h & mask
.vfh_lp:
    mov ecx, [r11 + 8 + rax * 4]
    test ecx, ecx
    jz .next_scope              ; empty slot -> not in this scope!
    dec ecx                     ; var_idx = slot_val - 1
    shl rcx, 6
    lea r10, [r9 + rcx]
    cmp [r10 + VAR_NAME_LEN], r13d
    jne .vfh_nx
    push rax
    push rdx
    push r8
    push r9
    push r10
    push r11
    lea rdi, [r10 + VAR_NAME]
    cmp r13, 31
    jbe .vfh_in
    mov rdi, [r10 + VAR_NAME]
.vfh_in:
    mov rsi, r13
    mov rdx, r12
    mov rcx, r13
    call str_eq
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdx
    pop rcx                     ; restore slot index into rcx -> eax
    test eax, eax
    jnz .found
    mov eax, ecx
.vfh_nx:
    inc eax
    and eax, edx
    jmp .vfh_lp
.var_l:
    test ecx, ecx
    jz .next_scope
    dec ecx
    mov rax, rcx
    shl rax, 6
    lea r10, [r9 + rax]
    cmp [r10 + VAR_NAME_LEN], r13d
    jne .var_l
    push rcx
    push r8
    push r9
    push r10
    lea rdi, [r10 + VAR_NAME]
    cmp r13, 31
    jbe .vf_in
    mov rdi, [r10 + VAR_NAME]
.vf_in:
    mov rsi, r13
    mov rdx, r12
    mov rcx, r13
    call str_eq
    pop r10
    pop r9
    pop r8
    pop rcx
    test eax, eax
    jnz .found
    jmp .var_l
.next_scope:
    dec r15d
    jz .not_found
    mov r14d, [r8 + SCP_PARENT]
    jmp .scope_l
.found:
    mov rax, r10
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.not_found:
    xor eax, eax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_decl_var_in_scope(rdi=vm, esi=scope_id, rdx=name, rcx=len, r8=val_ptr)
vm_decl_var_in_scope:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rdx
    mov r13, rcx
    mov r14, r8
    cmp esi, VM_MAX_SCOPES
    jae .done
    mov rax, rsi
    shl rax, 5
    lea r15, [rbx + VM_SCOPES_OFF + rax] ; scope*
    mov ecx, [r15 + SCP_COUNT]
    mov r9, [r15 + SCP_VARS_PTR]
    ; O(1) hash check for ANY scope with SCP_HASH_PTR != 0!
    mov r11, [r15 + SCP_HASH_PTR]
    test r11, r11
    jz .chk
    push r9
    push r11
    mov rdi, r12
    mov rsi, r13
    call vm_hash_str32
    pop r11
    pop r9
    mov edx, [r11]              ; mask
    and eax, edx
.chkh_lp:
    mov ecx, [r11 + 8 + rax * 4]
    test ecx, ecx
    jz .create
    dec ecx
    shl rcx, 6
    lea r10, [r9 + rcx]
    cmp [r10 + VAR_NAME_LEN], r13d
    jne .chkh_nx
    push rax
    push rdx
    push r9
    push r10
    push r11
    lea rdi, [r10 + VAR_NAME]
    cmp r13, 31
    jbe .chkh_in
    mov rdi, [r10 + VAR_NAME]
.chkh_in:
    mov rsi, r13
    mov rdx, r12
    mov rcx, r13
    call str_eq
    pop r11
    pop r10
    pop r9
    pop rdx
    pop rcx
    test eax, eax
    jnz .found_exist
    mov eax, ecx
.chkh_nx:
    inc eax
    and eax, edx
    jmp .chkh_lp
.chk:
    test ecx, ecx
    jz .create
    dec ecx
    mov rax, rcx
    shl rax, 6
    lea r10, [r9 + rax]
    cmp [r10 + VAR_NAME_LEN], r13d
    jne .chk
    push rcx
    push r9
    push r10
    lea rdi, [r10 + VAR_NAME]
    cmp r13, 31
    jbe .chk_in
    mov rdi, [r10 + VAR_NAME]
.chk_in:
    mov rsi, r13
    mov rdx, r12
    mov rcx, r13
    call str_eq
    pop r10
    pop r9
    pop rcx
    test eax, eax
    jnz .found_exist
    jmp .chk
.found_exist:
    test r14, r14
    jz .done                    ; hoist-only mode: keep existing binding untouched!
    jmp .update
.create:
    mov edx, [r15 + SCP_COUNT]
    inc edx
    mov rdi, rbx
    mov rsi, r15
    call vm_scope_ensure
    test eax, eax
    js .done
    mov eax, [r15 + SCP_COUNT]
    inc dword [r15 + SCP_COUNT]
    shl rax, 6
    mov r10, [r15 + SCP_VARS_PTR]
    add r10, rax
    cmp r13, 31
    ja .cr_heap_name
    push r10
    lea rdi, [r10 + VAR_NAME]
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    pop r10
    mov byte [r10 + VAR_NAME + r13], 0
    jmp .cr_set_meta
.cr_heap_name:
    push r10
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call vm_arena_strdup
    pop r10
    mov [r10 + VAR_NAME], rax
.cr_set_meta:
    mov [r10 + VAR_NAME_LEN], r13d
    mov dword [r10 + VAR_SCOPE], 0
    ; Maintain O(1) per-scope hash index once VAR_NAME + VAR_NAME_LEN are populated
    push r10
    mov rdi, rbx
    mov rsi, r15
    call vm_scope_hash_ensure
    pop r10
    test r14, r14
    jnz .update
    lea rdi, [r10 + VAR_VAL]
    call val_set_null
    jmp .done
.update:
    lea rdi, [r10 + VAR_VAL]
    mov rsi, r14
    call val_copy
    ; Sync global scope 0 declarations onto window HOBJ (ECMA-262 Global Environment Record)
    lea rax, [rbx + VM_SCOPES_OFF]
    cmp r15, rax
    jne .done
    cmp dword [rbx + VM_OBJ_COUNT], 0
    je .done
    mov rdi, rbx
    mov esi, [rbx + VM_WINDOW_OBJ]
    mov rdx, r12
    mov rcx, r13
    mov r8, r14
    call vm_hobj_set
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_decl_var(rdi=vm, rsi=name, rdx=len, rcx=val_ptr) -> declares in VM_CUR_SCOPE (let/const)
vm_decl_var:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov esi, [rdi + VM_CUR_SCOPE]
    jmp vm_decl_var_in_scope

; vm_decl_var_fn(rdi=vm, rsi=name, rdx=len, rcx=val_ptr) -> declares in nearest fn scope (var/function)
vm_decl_var_fn:
    mov r8, rcx
    mov rcx, rdx
    mov rdx, rsi
    mov esi, [rdi + VM_CUR_SCOPE]
.walk:
    test esi, esi
    jle .use0
    mov rax, rsi
    shl rax, 5
    test dword [rdi + VM_SCOPES_OFF + rax + SCP_FLAGS], 2
    jnz .go
    mov esi, [rdi + VM_SCOPES_OFF + rax + SCP_PARENT]
    jmp .walk
.use0:
    xor esi, esi
.go:
    jmp vm_decl_var_in_scope

; vm_set_var(rdi=vm, rsi=name, rdx=len, rcx=val_ptr)
vm_set_var:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    call vm_find_var
    test rax, rax
    jz .decl_global
    lea rdi, [rax + VAR_VAL]
    mov rsi, r14
    call val_copy
    ; If updated variable lives in global scope 0, also mirror onto window HOBJ!
    mov rcx, [rbx + VM_SCOPES_OFF + SCP_VARS_PTR]
    cmp rax, rcx
    jb .sv_done
    mov edx, [rbx + VM_SCOPES_OFF + SCP_COUNT]
    shl rdx, 6
    add rcx, rdx
    cmp rax, rcx
    jae .sv_done
    cmp dword [rbx + VM_OBJ_COUNT], 0
    je .sv_done
    mov rdi, rbx
    mov esi, [rbx + VM_WINDOW_OBJ]
    mov rdx, r12
    mov rcx, r13
    mov r8, r14
    call vm_hobj_set
.sv_done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.decl_global:
    ; Undeclared assignment creates global var in scope 0 AND mirrors onto window HOBJ!
    mov rdi, rbx
    xor esi, esi
    mov rdx, r12
    mov rcx, r13
    mov r8, r14
    call vm_decl_var_in_scope
    mov rdi, rbx
    mov esi, [rbx + VM_WINDOW_OBJ]
    mov rdx, r12
    mov rcx, r13
    mov r8, r14
    call vm_hobj_set
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_find_func(rdi=vm, rsi=name, rdx=len) -> rax = fn_idx or -1
vm_find_func:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14d, [rbx + VM_FN_COUNT]
.loop:
    test r14d, r14d
    jz .not_found
    dec r14d
    imul rax, r14, FN_SIZE
    lea rcx, [rbx + VM_FUNCS_OFF + rax]
    cmp [rcx + FN_NAME_LEN], r13d
    jne .loop
    push rcx
    lea rdi, [rcx + FN_NAME]
    mov rsi, r13
    mov rdx, r12
    mov rcx, r13
    call str_eq
    pop rcx
    test eax, eax
    jnz .found
    jmp .loop
.found:
    mov eax, r14d
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.not_found:
    mov rax, -1
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_capture_env(rdi=vm) -> eax = scope_id (or -1 if global scope 0)
; O(1) shared lexical closure capture!
vm_capture_env:
    mov eax, [rdi + VM_CUR_SCOPE]
    test eax, eax
    jz .global
    ret
.global:
    mov eax, -1
    ret

; vm_hoist_body(rdi=vm, rsi=src, rdx=src_len)
; Pre-scans depth-0 `function name(...) { ... }` declarations in src and binds them
; into the current function scope BEFORE statement execution (CRITICAL for Preact, React, htmx)!
vm_hoist_body:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 120                ; [rsp..71]=saved lexer state, [rsp+72..95]=tmp JsVal
    mov rbx, rdi
    test rsi, rsi
    jz .done
    test rdx, rdx
    jz .done

    ; Save VM lexer state
    mov rax, [rbx + VM_SRC]
    mov [rsp + 0], rax
    mov rax, [rbx + VM_SRC_LEN]
    mov [rsp + 8], rax
    mov rax, [rbx + VM_POS]
    mov [rsp + 16], rax
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 24], eax
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 32], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 40], rax
    mov rax, [rbx + VM_TOK_INT]
    mov [rsp + 48], rax
    mov eax, [rbx + VM_CAN_REGEX]
    mov [rsp + 56], eax

    mov [rbx + VM_SRC], rsi
    mov [rbx + VM_SRC_LEN], rdx
    mov qword [rbx + VM_POS], 0
    mov dword [rbx + VM_CAN_REGEX], 1
    xor r14d, r14d              ; brace depth = 0
    xor r15d, r15d              ; paren depth = 0
    mov dword [rsp + 104], 1    ; prev_allows_fn_decl = 1 (start / ; / { / })

    mov rdi, rbx
    call js_lex_next
.hl:
    cmp dword [rbx + VM_ERROR], 0
    jne .restore
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_EOF
    je .restore
    cmp eax, TOK_LBRACE
    je .h_lb
    cmp eax, TOK_RBRACE
    je .h_rb
    cmp eax, TOK_LPAREN
    je .h_lp
    cmp eax, TOK_RPAREN
    je .h_rp
    cmp eax, KW_FUNCTION
    jne .h_other
    test r14d, r14d
    jnz .h_other
    test r15d, r15d
    jnz .h_other
    cmp dword [rsp + 104], 0
    je .h_other
    ; Peek if next token is TOK_IDENT (named function declaration!)
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], TOK_IDENT
    jne .h_skip_expr
    mov rdi, rbx
    lea rsi, [rsp + 72]
    mov edx, 1
    call js_parse_func_lit
    mov dword [rsp + 104], 1
    jmp .hl
.h_skip_expr:
    mov dword [rsp + 104], 0
    jmp .hl
.h_lb:
    inc r14d
    mov dword [rsp + 104], 1
    jmp .h_next
.h_rb:
    test r14d, r14d
    jz .h_rb0
    dec r14d
.h_rb0:
    mov dword [rsp + 104], 1
    jmp .h_next
.h_lp:
    inc r15d
    mov dword [rsp + 104], 0
    jmp .h_next
.h_rp:
    test r15d, r15d
    jz .h_rp0
    dec r15d
.h_rp0:
    mov dword [rsp + 104], 0
    jmp .h_next
.h_other:
    xor ecx, ecx
    cmp eax, TOK_SEMI
    sete cl
    cmp eax, KW_ELSE
    jne .h_s
    mov ecx, 1
.h_s:
    mov [rsp + 104], ecx
.h_next:
    mov rdi, rbx
    call js_lex_next
    jmp .hl

.restore:
    mov dword [rbx + VM_ERROR], 0
    mov rax, [rsp + 0]
    mov [rbx + VM_SRC], rax
    mov rax, [rsp + 8]
    mov [rbx + VM_SRC_LEN], rax
    mov rax, [rsp + 16]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 24]
    mov [rbx + VM_TOK_KIND], eax
    mov rax, [rsp + 32]
    mov [rbx + VM_TOK_PTR], rax
    mov rax, [rsp + 40]
    mov [rbx + VM_TOK_LEN], rax
    mov rax, [rsp + 48]
    mov [rbx + VM_TOK_INT], rax
    mov eax, [rsp + 56]
    mov [rbx + VM_CAN_REGEX], eax
.done:
    add rsp, 120
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Recursive-Descent JSON Parser & Recursive JSON Serializer
; ============================================================================

; json_skip_ws(rdi=buf, rsi=pos, rdx=end) -> rax = new_pos
json_skip_ws:
    mov rax, rsi
.l:
    cmp rax, rdx
    jae .d
    movzx ecx, byte [rdi + rax]
    cmp cl, ' '
    je .i
    cmp cl, 9
    je .i
    cmp cl, 10
    je .i
    cmp cl, 13
    je .i
    ret
.i:
    inc rax
    jmp .l
.d:
    ret

; json_parse_string(rdi=vm, rsi=buf, rdx=pos_ptr, rcx=end, r8=out_ptr_ptr, r9=out_len_ptr) -> eax=0/-1
json_parse_string:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                ; vm
    mov r12, rsi                ; buf
    mov r13, rdx                ; pos_ptr
    mov r14, rcx                ; end
    mov r15, [r13]              ; pos
    cmp r15, r14
    jae .err
    cmp byte [r12 + r15], '"'
    jne .err
    inc r15
    push r8
    push r9

    mov eax, [rbx + VM_ARENA_USED]
    add eax, 7
    and eax, ~7
    mov r8, [rbx + VM_ARENA_PTR]
    add r8, rax                 ; dst
    xor r9, r9                  ; len
    mov r10, VM_ARENA_CAP
    sub r10, rax
    cmp r10, 2
    jb .err_pop
    dec r10
.loop:
    cmp r15, r14
    jae .err_pop
    movzx eax, byte [r12 + r15]
    inc r15
    cmp al, '"'
    je .done
    cmp al, '\'
    jne .emit
    cmp r15, r14
    jae .err_pop
    movzx eax, byte [r12 + r15]
    inc r15
    cmp al, 'n'
    je .en
    cmp al, 't'
    je .et
    cmp al, 'r'
    je .er
    cmp al, 'b'
    je .eb
    cmp al, 'f'
    je .ef
    cmp al, 'u'
    je .eu
    jmp .emit
.en: mov al, 10
     jmp .emit
.et: mov al, 9
     jmp .emit
.er: mov al, 13
     jmp .emit
.eb: mov al, 8
     jmp .emit
.ef: mov al, 12
     jmp .emit
.eu:
    ; Basic \uXXXX -> low byte if <= 0x7F else '?'
    lea rcx, [r15 + 4]
    cmp rcx, r14
    ja .err_pop
    push r8
    push r9
    push r10
    sub rsp, 16
    lea rdi, [r12 + r15]
    mov esi, 4
    mov rdx, rsp
    call hex_to_u64
    mov rax, [rsp]
    add rsp, 16
    pop r10
    pop r9
    pop r8
    add r15, 4
    cmp rax, 127
    jbe .emit
    mov al, '?'
.emit:
    cmp r9, r10
    jae .loop
    mov [r8 + r9], al
    inc r9
    jmp .loop
.done:
    mov byte [r8 + r9], 0
    mov rax, r8
    sub rax, [rbx + VM_ARENA_PTR]
    lea rax, [rax + r9 + 1]
    mov [rbx + VM_ARENA_USED], eax
    mov [r13], r15
    pop rcx                     ; out_len_ptr
    pop rdx                     ; out_ptr_ptr
    mov [rdx], r8
    mov [rcx], r9
    xor eax, eax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.err_pop:
    pop r9
    pop r8
.err:
    mov eax, -1
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; json_parse_val(rdi=vm, rsi=buf, rdx=pos_ptr, rcx=end, r8=out_val, r9d=depth) -> eax=0/-1
json_parse_val:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64                 ; [rsp..23]=tmp_val, [rsp+24]=kp, [rsp+32]=kl, [rsp+40]=depth, [rsp+48]=id
    mov rbx, rdi                ; vm
    mov r12, rsi                ; buf
    mov r13, rdx                ; pos_ptr
    mov r14, rcx                ; end
    mov r15, r8                 ; out_val
    mov [rsp + 40], r9d

    cmp r9d, 32
    jae .err
    mov rdi, r15
    call val_set_null

    mov rdi, r12
    mov rsi, [r13]
    mov rdx, r14
    call json_skip_ws
    mov [r13], rax
    cmp rax, r14
    jae .err

    movzx ecx, byte [r12 + rax]
    cmp cl, '"'
    je .j_str
    cmp cl, '{'
    je .j_obj
    cmp cl, '['
    je .j_arr
    cmp cl, 't'
    je .j_true
    cmp cl, 'f'
    je .j_false
    cmp cl, 'n'
    je .j_null
    cmp cl, '-'
    je .j_num
    cmp cl, '0'
    jb .err
    cmp cl, '9'
    jbe .j_num
    jmp .err

.j_str:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    lea r8, [rsp + 24]
    lea r9, [rsp + 32]
    call json_parse_string
    test eax, eax
    js .err
    mov dword [r15 + VAL_TYPE], JVT_STR
    mov rax, [rsp + 24]
    mov [r15 + VAL_DATA], rax
    mov rax, [rsp + 32]
    mov [r15 + VAL_LEN], rax
    jmp .ok

.j_true:
    lea rdx, [rax + 4]
    cmp rdx, r14
    ja .err
    lea rdi, [r12 + rax]
    mov esi, 4
    lea rdx, [rel s_kw_true]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .err
    add qword [r13], 4
    mov dword [r15 + VAL_TYPE], JVT_BOOL
    mov qword [r15 + VAL_DATA], 1
    jmp .ok

.j_false:
    lea rdx, [rax + 5]
    cmp rdx, r14
    ja .err
    lea rdi, [r12 + rax]
    mov esi, 5
    lea rdx, [rel s_kw_false]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .err
    add qword [r13], 5
    mov dword [r15 + VAL_TYPE], JVT_BOOL
    mov qword [r15 + VAL_DATA], 0
    jmp .ok

.j_null:
    lea rdx, [rax + 4]
    cmp rdx, r14
    ja .err
    lea rdi, [r12 + rax]
    mov esi, 4
    lea rdx, [rel s_kw_null]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .err
    add qword [r13], 4
    jmp .ok

.j_num:
    ; Scan ahead to detect whether float ('.', 'e', 'E') or integer
    mov rcx, rax
    cmp byte [r12 + rcx], '-'
    jne .jn_d
    inc rcx
    cmp rcx, r14
    jae .err
.jn_d:
    movzx edx, byte [r12 + rcx]
    sub edx, '0'
    cmp edx, 9
    ja .err
    xor r8d, r8d                ; is_flt = 0
.jn_s:
    cmp rcx, r14
    jae .jn_end
    movzx edx, byte [r12 + rcx]
    cmp dl, '.'
    je .jn_f
    cmp dl, 'e'
    je .jn_f
    cmp dl, 'E'
    je .jn_f
    sub edx, '0'
    cmp edx, 9
    ja .jn_end
    inc rcx
    jmp .jn_s
.jn_f:
    mov r8d, 1
.jn_end:
    test r8d, r8d
    jnz .jn_flt
    lea rdi, [r12 + rax]
    mov rsi, r14
    sub rsi, rax
    lea rdx, [rsp + 24]
    call dec_to_i64
    test rax, rax
    jz .err
    add [r13], rax
    mov dword [r15 + VAL_TYPE], JVT_INT
    mov rax, [rsp + 24]
    mov [r15 + VAL_DATA], rax
    jmp .ok
.jn_flt:
    lea rdi, [r12 + rax]
    mov rsi, r14
    sub rsi, rax
    lea rdx, [rsp + 24]
    call str_to_f64
    test rax, rax
    jz .err
    add [r13], rax
    mov dword [r15 + VAL_TYPE], JVT_FLOAT
    mov rax, [rsp + 24]
    mov [r15 + VAL_DATA], rax
    jmp .ok

.j_arr:
    inc qword [r13]             ; skip '['
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .err
    mov [rsp + 48], eax
    mov dword [r15 + VAL_TYPE], JVT_ARR
    mov [r15 + VAL_DATA], rax

    mov rdi, r12
    mov rsi, [r13]
    mov rdx, r14
    call json_skip_ws
    mov [r13], rax
    cmp rax, r14
    jae .err
    cmp byte [r12 + rax], ']'
    je .ja_end
.ja_l:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    mov r8, rsp
    mov r9d, [rsp + 40]
    inc r9d
    call json_parse_val
    test eax, eax
    js .err
    mov rdi, rbx
    mov esi, [rsp + 48]
    mov rdx, rsp
    call vm_harr_push
    mov rdi, r12
    mov rsi, [r13]
    mov rdx, r14
    call json_skip_ws
    mov [r13], rax
    cmp rax, r14
    jae .err
    cmp byte [r12 + rax], ']'
    je .ja_end
    cmp byte [r12 + rax], ','
    jne .err
    inc qword [r13]
    jmp .ja_l
.ja_end:
    inc qword [r13]
    jmp .ok

.j_obj:
    inc qword [r13]             ; skip '{'
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .err
    mov [rsp + 48], eax
    mov dword [r15 + VAL_TYPE], JVT_HOBJ
    mov [r15 + VAL_DATA], rax

    mov rdi, r12
    mov rsi, [r13]
    mov rdx, r14
    call json_skip_ws
    mov [r13], rax
    cmp rax, r14
    jae .err
    cmp byte [r12 + rax], '}'
    je .jo_end
.jo_l:
    mov rdi, r12
    mov rsi, [r13]
    mov rdx, r14
    call json_skip_ws
    mov [r13], rax
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    lea r8, [rsp + 24]
    lea r9, [rsp + 32]
    call json_parse_string
    test eax, eax
    js .err
    mov rdi, r12
    mov rsi, [r13]
    mov rdx, r14
    call json_skip_ws
    mov [r13], rax
    cmp rax, r14
    jae .err
    cmp byte [r12 + rax], ':'
    jne .err
    inc qword [r13]
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    mov r8, rsp
    mov r9d, [rsp + 40]
    inc r9d
    call json_parse_val
    test eax, eax
    js .err
    mov rdi, rbx
    mov esi, [rsp + 48]
    mov rdx, [rsp + 24]
    mov rcx, [rsp + 32]
    mov r8, rsp
    call vm_hobj_set
    mov rdi, r12
    mov rsi, [r13]
    mov rdx, r14
    call json_skip_ws
    mov [r13], rax
    cmp rax, r14
    jae .err
    cmp byte [r12 + rax], '}'
    je .jo_end
    cmp byte [r12 + rax], ','
    jne .err
    inc qword [r13]
    jmp .jo_l
.jo_end:
    inc qword [r13]
.ok:
    xor eax, eax
    jmp .ret
.err:
    mov eax, -1
.ret:
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; json_parse_str(rdi=vm, rsi=str_ptr, rdx=str_len, rcx=out_val)
json_parse_str:
    push rbx
    push r12
    push r13
    sub rsp, 16                 ; [rsp]=pos
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov qword [rsp], 0
    mov r8, rcx
    mov rdx, rsp
    mov rcx, r13
    xor r9d, r9d
    call json_parse_val
    test eax, eax
    js .bad
    ; Verify no trailing garbage
    mov rdi, r12
    mov rsi, [rsp]
    mov rdx, r13
    call json_skip_ws
    cmp rax, r13
    jne .bad
    add rsp, 16
    pop r13
    pop r12
    pop rbx
    ret
.bad:
    mov rdi, rbx
    mov esi, OBJ_SYNTAXERR_CTOR
    lea rdx, [rel s_err_json_vm]
    mov ecx, 12
    call es_throw_err
    add rsp, 16
    pop r13
    pop r12
    pop rbx
    ret

; json_emit_escaped(rdi=buf, rsi=pos_ptr, rdx=cap, rcx=str_ptr, r8=str_len)
json_emit_escaped:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, [r12]
    cmp r14, r13
    jae .done
    mov byte [rbx + r14], '"'
    inc r14
    xor r9, r9
.loop:
    cmp r9, r8
    jae .close
    lea rax, [r14 + 2]
    cmp rax, r13
    jae .close
    movzx eax, byte [rcx + r9]
    cmp al, '"'
    je .esc_same
    cmp al, '\'
    je .esc_same
    cmp al, 10
    je .esc_n
    cmp al, 13
    je .esc_r
    cmp al, 9
    je .esc_t
    mov [rbx + r14], al
    inc r14
    jmp .next
.esc_n: mov al, 'n'
        jmp .esc_same
.esc_r: mov al, 'r'
        jmp .esc_same
.esc_t: mov al, 't'
.esc_same:
    mov byte [rbx + r14], '\'
    mov [rbx + r14 + 1], al
    add r14, 2
.next:
    inc r9
    jmp .loop
.close:
    cmp r14, r13
    jae .done
    mov byte [rbx + r14], '"'
    inc r14
.done:
    mov [r12], r14
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; json_stringify_rec(rdi=vm, rsi=val, rdx=buf, rcx=pos_ptr, r8=cap, r9d=depth)
json_stringify_rec:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64                 ; [rsp..47]=num_buf, [rsp+48]=cap, [rsp+56]=depth
    mov rbx, rdi                ; vm
    mov r12, rsi                ; val
    mov r13, rdx                ; buf
    mov r14, rcx                ; pos_ptr
    mov [rsp + 48], r8
    mov [rsp + 56], r9d

    cmp r9d, 24
    jae .emit_null
    mov eax, [r12 + VAL_TYPE]
    cmp eax, JVT_INT
    je .s_int
    cmp eax, JVT_FLOAT
    je .s_flt
    cmp eax, JVT_BOOL
    je .s_bool
    cmp eax, JVT_STR
    je .s_str
    cmp eax, JVT_ARR
    je .s_arr
    cmp eax, JVT_HOBJ
    je .s_obj

.emit_null:
    lea rsi, [rel s_kw_null]
    mov edx, 4
    call .append_raw
    jmp .done

.s_bool:
    cmp qword [r12 + VAL_DATA], 0
    je .sb_f
    lea rsi, [rel s_kw_true]
    mov edx, 4
    call .append_raw
    jmp .done
.sb_f:
    lea rsi, [rel s_kw_false]
    mov edx, 5
    call .append_raw
    jmp .done

.s_int:
    mov rdi, [r12 + VAL_DATA]
    mov rsi, rsp
    call i64_to_dec
    mov rsi, rsp
    mov rdx, rax
    call .append_raw
    jmp .done

.s_flt:
    movsd xmm0, [r12 + VAL_DATA]
    mov rdi, rsp
    call f64_to_str
    mov rsi, rsp
    mov rdx, rax
    call .append_raw
    jmp .done

.s_str:
    mov rdi, r13
    mov rsi, r14
    mov rdx, [rsp + 48]
    mov rcx, [r12 + VAL_DATA]
    mov r8, [r12 + VAL_LEN]
    call json_emit_escaped
    jmp .done

.s_arr:
    mov al, '['
    call .append_ch
    mov eax, [r12 + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .sa_end
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r15, [r11 +  rax]
    pop r11
    xor ecx, ecx
.sa_l:
    cmp ecx, [r15 + HARR_LEN]
    jae .sa_end
    push rcx
    test ecx, ecx
    jz .sa_el
    mov al, ','
    call .append_ch
.sa_el:
    mov rcx, [rsp]
    imul rax, rcx, VAL_SIZE
    mov rsi, [r15 + HARR_DATA]
    add rsi, rax
    mov rdi, rbx
    mov rdx, r13
    mov rcx, r14
    mov r8, [rsp + 48 + 8]
    mov r9d, [rsp + 56 + 8]
    inc r9d
    call json_stringify_rec
    pop rcx
    inc ecx
    jmp .sa_l
.sa_end:
    mov al, ']'
    call .append_ch
    jmp .done

.s_obj:
    mov al, '{'
    call .append_ch
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .so_end
    imul rax, HOBJ_SIZE
    lea r15, [rbx + VM_OBJS_OFF + rax]
    xor ecx, ecx
.so_l:
    cmp ecx, [r15 + HOBJ_PROP_COUNT]
    jae .so_end
    push rcx
    test ecx, ecx
    jz .so_pr
    mov al, ','
    call .append_ch
.so_pr:
    mov rcx, [rsp]
    imul rax, rcx, PROP_SIZE
    push rax
    mov r10, [r15 + HOBJ_PROPS_PTR]
    mov rdi, r13
    mov rsi, r14
    mov rdx, [rsp + 48 + 16]
    mov rcx, [r10 + rax + PROP_KEY_PTR]
    mov r8, [r10 + rax + PROP_KEY_LEN]
    call json_emit_escaped
    mov al, ':'
    call .append_ch
    pop rax
    mov r10, [r15 + HOBJ_PROPS_PTR]
    lea rsi, [r10 + rax + PROP_VAL]
    mov rdi, rbx
    mov rdx, r13
    mov rcx, r14
    mov r8, [rsp + 48 + 8]
    mov r9d, [rsp + 56 + 8]
    inc r9d
    call json_stringify_rec
    pop rcx
    inc ecx
    jmp .so_l
.so_end:
    mov al, '}'
    call .append_ch
    jmp .done

; Local helpers (use r13=buf, r14=pos_ptr; cap is at [rbp - 56] regardless of push depth!)
.append_ch:
    mov rcx, [r14]
    cmp rcx, [rbp - 56]
    jae .ac_ret
    mov [r13 + rcx], al
    inc qword [r14]
.ac_ret:
    ret

.append_raw:
    mov rcx, [r14]
    mov r8, [rbp - 56]
    sub r8, rcx
    cmp rdx, r8
    cmova rdx, r8
    test rdx, rdx
    jz .ac_ret
    lea rdi, [r13 + rcx]
    push rdx
    call mem_copy
    pop rdx
    add [r14], rdx
    ret

.done:
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; json_stringify_val(rdi=vm, rsi=val, rdx=out_val)
json_stringify_val:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 4128               ; [rsp..4095]=buf, [rsp+4096]=pos
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov qword [rsp + 4096], 0

    mov rdi, rbx
    mov rsi, r12
    mov rdx, rsp
    lea rcx, [rsp + 4096]
    mov r8d, 4095
    xor r9d, r9d
    call json_stringify_rec

    mov rdi, rbx
    mov rsi, rsp
    mov rdx, [rsp + 4096]
    call vm_arena_strdup
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov rax, [rsp + 4096]
    mov [r13 + VAL_LEN], rax

    add rsp, 4128
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Style Property JS -> CSS Mapping (generic camelCase -> kebab-case) & Update
; map_js_style_prop(rdi=ptr, rsi=len) -> rax=ptr, rdx=len
; ============================================================================
map_js_style_prop:
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
    test r13, r13
    jz .m_pass
    ; Preserve CSS custom properties (--fooBar) verbatim
    cmp r13, 2
    jb .m_scan
    cmp word [r12], '--'
    je .m_pass
    ; Special case cssFloat -> float
    cmp r13, 8
    jne .m_scan
    cmp dword [r12], 'cssF'
    jne .m_scan
    cmp dword [r12 + 4], 'loat'
    jne .m_scan
    lea rax, [rel .s_float]
    mov edx, 5
    jmp .ret
.m_scan:
    xor ecx, ecx
.m_scan_lp:
    cmp rcx, r13
    jae .m_pass
    movzx eax, byte [r12 + rcx]
    cmp al, 'A'
    jb .m_scan_nxt
    cmp al, 'Z'
    jbe .m_convert
.m_scan_nxt:
    inc rcx
    jmp .m_scan_lp
.m_convert:
    lea r8, [rel g_kebab_buf]
    xor edx, edx
    ; Vendor prefix: webkitX / mozX / msX -> leading '-'
    cmp r13, 7
    jb .m_cv_lp
    cmp dword [r12], 'webk'
    jne .m_cv_lp
    cmp word [r12 + 4], 'it'
    jne .m_cv_lp
    movzx eax, byte [r12 + 6]
    cmp al, 'A'
    jb .m_cv_lp
    cmp al, 'Z'
    ja .m_cv_lp
    mov byte [r8], '-'
    inc edx
.m_cv_lp:
    xor ecx, ecx
.m_cv_next:
    cmp rcx, r13
    jae .m_cv_done
    cmp rdx, 124
    jae .m_cv_done
    movzx eax, byte [r12 + rcx]
    cmp al, 'A'
    jb .m_cv_put
    cmp al, 'Z'
    ja .m_cv_put
    mov byte [r8 + rdx], '-'
    inc edx
    add al, 32
.m_cv_put:
    mov [r8 + rdx], al
    inc edx
    inc rcx
    jmp .m_cv_next
.m_cv_done:
    mov rax, r8
    jmp .ret
.m_pass:
    mov rax, r12
    mov rdx, r13
.ret:
    pop r13
    pop r12
    ret
.s_float: db "float", 0

; ============================================================================
; vm_dom_style_update(rdi=doc, esi=node_idx, rdx=prop_ptr, rcx=prop_len,
;                     r8=val_ptr, r9=val_len)
; Replaces or removes (when trimmed val_len == 0) `prop` in node's `style` attr.
; ============================================================================
vm_dom_style_update:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..1023] = rebuilt style buffer
    ; [rsp+1024]=prop_ptr, [rsp+1032]=prop_len, [rsp+1040]=val_ptr, [rsp+1048]=val_len
    ; [rsp+1056]=old_ptr,  [rsp+1064]=old_len,  [rsp+1072]=out_len
    sub rsp, 1088
    mov rbx, rdi                ; doc
    mov r12d, esi               ; node_idx
    test rbx, rbx
    jz .su_done
    test r12d, r12d
    js .su_done
    cmp r12d, [rbx + DOC_NODE_COUNT]
    jae .su_done
    test rcx, rcx
    jz .su_done

    mov [rsp + 1024], rdx
    mov [rsp + 1032], rcx
    ; Trim ASCII whitespace from val
.su_tl:
    test r9, r9
    jz .su_t_done
    movzx eax, byte [r8]
    cmp al, ' '
    ja .su_tr
    inc r8
    dec r9
    jmp .su_tl
.su_tr:
    test r9, r9
    jz .su_t_done
    movzx eax, byte [r8 + r9 - 1]
    cmp al, ' '
    ja .su_t_done
    dec r9
    jmp .su_tr
.su_t_done:
    mov [rsp + 1040], r8
    mov [rsp + 1048], r9

    ; Fetch existing style attribute
    mov qword [rsp + 1056], 0
    mov qword [rsp + 1064], 0
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_style]
    mov ecx, 5
    lea r8, [rsp + 1056]
    lea r9, [rsp + 1064]
    call dom_get_attr

    mov qword [rsp + 1072], 0
    mov r13, [rsp + 1056]       ; cur ptr
    mov r14, [rsp + 1064]       ; remaining len
    test r13, r13
    jz .su_append_new
    lea r15, [r13 + r14]        ; end ptr

.su_decl_lp:
    cmp r13, r15
    jae .su_append_new
    ; Skip whitespace and stray ';'
    movzx eax, byte [r13]
    cmp al, ' '
    jbe .su_skip_c
    cmp al, ';'
    je .su_skip_c
    jmp .su_decl_start
.su_skip_c:
    inc r13
    jmp .su_decl_lp

.su_decl_start:
    ; Scan to ';' or end, tracking first ':' (outside quotes/parens)
    mov r8, r13                 ; decl_start
    xor r9, r9                  ; colon_ptr (0 = none)
    xor ecx, ecx                ; paren depth
    mov r10, r13
.su_scan_semi:
    cmp r10, r15
    jae .su_decl_end
    movzx eax, byte [r10]
    cmp al, '('
    jne .su_sc1
    inc ecx
    jmp .su_sc_nxt
.su_sc1:
    cmp al, ')'
    jne .su_sc2
    test ecx, ecx
    jz .su_sc_nxt
    dec ecx
    jmp .su_sc_nxt
.su_sc2:
    test ecx, ecx
    jnz .su_sc_nxt
    cmp al, ';'
    je .su_decl_end
    cmp al, ':'
    jne .su_sc_nxt
    test r9, r9
    jnz .su_sc_nxt
    mov r9, r10
.su_sc_nxt:
    inc r10
    jmp .su_scan_semi

.su_decl_end:
    mov r13, r10
    cmp r13, r15
    jae .su_chk_colon
    inc r13                     ; skip ';'
.su_chk_colon:
    test r9, r9
    jz .su_decl_lp
    ; Trim trailing spaces on key [r8, r9)
    mov rdx, r9
.su_ktrim:
    cmp rdx, r8
    jbe .su_decl_lp
    cmp byte [rdx - 1], ' '
    ja .su_kcmp
    dec rdx
    jmp .su_ktrim
.su_kcmp:
    sub rdx, r8                 ; key_len
    push r8
    push r10
    mov rdi, r8
    mov rsi, rdx
    mov rdx, [rsp + 1024 + 16]
    mov rcx, [rsp + 1032 + 16]
    call str_eq_ci
    pop r10
    pop r8
    test eax, eax
    jnz .su_decl_lp             ; strip matching property!

    ; Copy non-matching decl [r8, r10) + ';' into output buffer
    mov rdx, r10
    sub rdx, r8
    mov rcx, [rsp + 1072]
    lea rax, [rcx + rdx + 1]
    cmp rax, 1020
    ja .su_decl_lp
    lea rdi, [rsp + rcx]
    mov rsi, r8
    push rcx
    push rdx
    call mem_copy
    pop rdx
    pop rcx
    add rcx, rdx
    mov byte [rsp + rcx], ';'
    inc rcx
    mov [rsp + 1072], rcx
    jmp .su_decl_lp

.su_append_new:
    mov r8, [rsp + 1040]
    mov r9, [rsp + 1048]
    test r9, r9
    jz .su_remove_inline

    ; Apply inline prop immediately onto node
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    lea rdi, [rax + rcx]
    mov rsi, [rsp + 1024]
    mov rdx, [rsp + 1032]
    mov rcx, r8
    mov r8, r9
    call css_parse_inline_prop

    ; Append prop:val; to buffer
    mov rcx, [rsp + 1072]
    mov rdx, [rsp + 1032]
    mov r9, [rsp + 1048]
    lea rax, [rcx + rdx + 2]
    add rax, r9
    cmp rax, 1020
    ja .su_commit
    lea rdi, [rsp + rcx]
    mov rsi, [rsp + 1024]
    push rcx
    push rdx
    call mem_copy
    pop rdx
    pop rcx
    add rcx, rdx
    mov byte [rsp + rcx], ':'
    inc rcx
    lea rdi, [rsp + rcx]
    mov rsi, [rsp + 1040]
    mov rdx, [rsp + 1048]
    push rcx
    push rdx
    call mem_copy
    pop rdx
    pop rcx
    add rcx, rdx
    mov byte [rsp + rcx], ';'
    inc rcx
    mov [rsp + 1072], rcx
    jmp .su_commit

.su_remove_inline:
    ; If removing "display" while node is DISPLAY_NONE, clear DISPLAY_NONE immediately
    mov rdi, [rsp + 1024]
    mov rsi, [rsp + 1032]
    lea rdx, [rel s_js_display]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jz .su_commit
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    cmp byte [rax + rcx + NODE_STYLE_DISPLAY], DISPLAY_NONE
    jne .su_commit
    mov byte [rax + rcx + NODE_STYLE_DISPLAY], DISPLAY_BLOCK

.su_commit:
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_style]
    mov ecx, 5
    mov r8, rsp
    mov r9, [rsp + 1072]
    call dom_set_attr
    mov dword [rbx + DOC_DIRTY], 1

.su_done:
    add rsp, 1088
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; js_lval_store(rdi=vm, rsi=lv_ptr, rdx=val_ptr)
js_lval_store:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 1088
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    cmp dword [rbx + VM_SKIPPING], 0
    jne .done
    cmp dword [rbx + VM_ERROR], 0
    jne .done

    mov eax, [r12 + LV_KIND]
    cmp eax, LV_VAR
    je .st_var
    cmp eax, LV_DOC_TITLE
    je .st_title
    cmp eax, LV_NODE_PROP
    je .st_node_prop
    cmp eax, LV_STYLE_PROP
    je .st_style_prop
    cmp eax, LV_OBJ_PROP
    je .st_obj_prop
    cmp eax, LV_ARR_ELEM
    je .st_arr_elem
    cmp eax, LV_BYTES_ELEM
    je .st_bytes_elem
    cmp eax, LV_CTX2D_PROP
    je .st_ctx2d_prop
    cmp eax, LV_DOC_COOKIE
    je .st_doc_cookie
    cmp eax, LV_WS_PROP
    je .st_ws_prop
    cmp eax, LV_INT32_ELEM
    je .st_int32_elem
    cmp eax, LV_F64_ELEM
    je .st_f64_elem
    cmp eax, LV_F32_ELEM
    je .st_f32_elem
    cmp eax, LV_FN_PROP
    je .st_fn_prop
    cmp eax, LV_DATASET_PROP
    je .st_dataset_prop
    cmp eax, LV_DOC_EXPANDO
    je .st_doc_expando
    cmp eax, LV_ARR_LEN
    je .st_arr_len
    cmp eax, LV_ARR_PROP
    je .st_arr_prop
    ; Non-strict JS assignment to primitive property / unresolvable LV_NONE: silent no-op (never fatal VM_ERROR!)
    jmp .done

.st_arr_prop:
    mov eax, [r12 + LV_NODE_IDX]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .done
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea rcx, [r11 +  rax]
    pop r11
    mov esi, [rcx + HARR_EXP_OBJ]
    test esi, esi
    jns .sap_set
    push rcx
    mov rdi, rbx
    call vm_hobj_new
    pop rcx
    test eax, eax
    js .done
    mov [rcx + HARR_EXP_OBJ], eax
    mov esi, eax
.sap_set:
    mov rdi, rbx
    mov rdx, [r12 + LV_NAME_PTR]
    mov rcx, [r12 + LV_NAME_LEN]
    mov r8, r13
    call vm_hobj_set
    jmp .done

.st_arr_len:
    mov eax, [r12 + LV_NODE_IDX]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .done
    push rax
    mov rdi, r13
    call val_to_int
    test rax, rax
    jns .sal_pos
    xor eax, eax
.sal_pos:
    pop rcx
    shl rcx, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r8, [r11 +  rcx]
    pop r11
    mov edx, [r8 + HARR_CAP]
    cmp eax, edx
    jbe .sal_set
    mov eax, edx
.sal_set:
    mov [r8 + HARR_LEN], eax
    jmp .done

.st_fn_prop:
    mov rdi, rbx
    mov esi, [r12 + LV_NODE_IDX]
    call vm_get_fn_obj
    test eax, eax
    js .done
    mov rdi, rbx
    mov esi, eax
    mov rdx, [r12 + LV_NAME_PTR]
    mov rcx, [r12 + LV_NAME_LEN]
    mov r8, r13
    call vm_hobj_set
    jmp .done

.st_dataset_prop:
    mov rdi, rbx
    mov esi, [r12 + LV_NODE_IDX]
    mov rdx, [r12 + LV_NAME_PTR]
    mov rcx, [r12 + LV_NAME_LEN]
    mov r8, r13
    call es_dataset_set
    jmp .done

.st_doc_expando:
    mov rdi, rbx
    mov esi, [rbx + VM_DOC_OBJ]
    mov rdx, [r12 + LV_NAME_PTR]
    mov rcx, [r12 + LV_NAME_LEN]
    mov r8, r13
    call vm_hobj_set
    jmp .done

.st_doc_cookie:
    mov rdi, rbx
    mov rsi, r13
    lea rdx, [rsp + 1024]
    lea rcx, [rsp + 1032]
    call val_to_str
    mov rdi, rbx
    lea rsi, [rsp + 1040]
    lea rdx, [rsp + 1048]
    call vm_get_cookie_host
    mov rdi, [rsp + 1040]
    mov rsi, [rsp + 1048]
    mov rdx, [rsp + 1024]
    mov rcx, [rsp + 1032]
    call http_cookie_set
    jmp .done

.st_ws_prop:
    mov rdi, rbx
    mov esi, [r12 + LV_NODE_IDX]
    mov rdx, [r12 + LV_NAME_PTR]
    mov rcx, [r12 + LV_NAME_LEN]
    mov r8, r13
    call vm_ws_set_prop
    jmp .done

.st_var:
    mov rdi, rbx
    mov rsi, [r12 + LV_NAME_PTR]
    mov rdx, [r12 + LV_NAME_LEN]
    mov rcx, r13
    call vm_set_var
    jmp .done

.st_obj_prop:
    mov rdi, rbx
    mov esi, [r12 + LV_NODE_IDX]
    mov rdx, [r12 + LV_NAME_PTR]
    mov rcx, [r12 + LV_NAME_LEN]
    mov r8, r13
    call vm_hobj_set
    jmp .done

.st_arr_elem:
    mov rdi, rbx
    mov esi, [r12 + LV_NODE_IDX]
    mov rdx, [r12 + LV_NAME_PTR]
    mov rcx, r13
    call vm_harr_set
    jmp .done

.st_bytes_elem:
    mov r14, [r12 + LV_NAME_LEN] ; index
    mov eax, [r12 + LV_NODE_IDX] ; length
    cmp r14, rax
    jae .done
    mov rdi, r13
    call val_to_int
    mov rcx, [r12 + LV_NAME_PTR]
    mov [rcx + r14], al
    jmp .done

.st_int32_elem:
    mov r14, [r12 + LV_NAME_LEN] ; elem index
    mov eax, [r12 + LV_NODE_IDX] ; elem count
    cmp r14, rax
    jae .done
    mov rdi, r13
    call val_to_int
    mov rcx, [r12 + LV_NAME_PTR]
    mov [rcx + r14 * 4], eax
    jmp .done

.st_f64_elem:
    mov r14, [r12 + LV_NAME_LEN] ; elem index
    mov eax, [r12 + LV_NODE_IDX] ; elem count
    cmp r14, rax
    jae .done
    mov rdi, r13
    call val_to_f64
    mov rcx, [r12 + LV_NAME_PTR]
    movsd [rcx + r14 * 8], xmm0
    jmp .done

.st_f32_elem:
    mov r14, [r12 + LV_NAME_LEN] ; elem index
    mov eax, [r12 + LV_NODE_IDX] ; elem count
    cmp r14, rax
    jae .done
    mov rdi, r13
    call val_to_f64
    cvtsd2ss xmm0, xmm0
    mov rcx, [r12 + LV_NAME_PTR]
    movss [rcx + r14 * 4], xmm0
    jmp .done

.st_ctx2d_prop:
    ; ctx.fillStyle = colorStr
    mov rdi, [r12 + LV_NAME_PTR]
    mov rsi, [r12 + LV_NAME_LEN]
    lea rdx, [rel s_fillStyle]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .done
    mov rdi, rbx
    mov rsi, r13
    lea rdx, [rsp + 1024]
    lea rcx, [rsp + 1032]
    call val_to_str
    mov rdi, [rsp + 1024]
    mov rsi, [rsp + 1032]
    lea rdx, [rsp + 1040]
    call css_parse_color
    test eax, eax
    jz .done
    mov edi, [r12 + LV_NODE_IDX]
    mov esi, [rsp + 1040]
    call canvas_set_fill_style
    jmp .done

.st_title:
    mov rdi, rbx
    mov rsi, r13
    lea rdx, [rsp + 1024]
    lea rcx, [rsp + 1032]
    call val_to_str
    mov r14, [rbx + VM_DOC]
    lea rdi, [r14 + DOC_ARENA]
    mov rsi, [rsp + 1024]
    mov rdx, [rsp + 1032]
    call arena_strdup
    test rax, rax
    jz .done
    mov [r14 + DOC_TITLE_PTR], rax
    mov eax, [rsp + 1032]
    mov [r14 + DOC_TITLE_LEN], eax
    mov dword [r14 + DOC_DIRTY], 1
    jmp .done

.st_node_prop:
    mov r14, [rbx + VM_DOC]
    mov r15d, [r12 + LV_NODE_IDX]
    ; Check textContent / innerHTML against node's expando prototype chain first
    ; (critical for ShadowRoot.prototype / ShadyDOM / Custom Element overrides!).
    mov rdi, [r12 + LV_NAME_PTR]
    mov rsi, [r12 + LV_NAME_LEN]
    lea rdx, [rel s_textContent]
    mov ecx, 11
    call str_eq
    test eax, eax
    jnz .st_np_chk_exp
    mov rdi, [r12 + LV_NAME_PTR]
    mov rsi, [r12 + LV_NAME_LEN]
    lea rdx, [rel s_innerHTML]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .st_np_str
.st_np_chk_exp:
    mov rdi, rbx
    mov esi, r15d
    call vm_peek_node_expando
    test eax, eax
    js .st_np_str
    mov rdi, rbx
    mov esi, eax
    mov rdx, [r12 + LV_NAME_PTR]
    mov rcx, [r12 + LV_NAME_LEN]
    mov r8, r13
    call vm_hobj_set
    jmp .done
.st_np_str:
    mov rdi, rbx
    mov rsi, r13
    lea rdx, [rsp + 1024]
    lea rcx, [rsp + 1032]
    call val_to_str

    mov rdi, [r12 + LV_NAME_PTR]
    mov rsi, [r12 + LV_NAME_LEN]
    lea rdx, [rel s_textContent]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .np_inner
    ; Per DOM spec, node.textContent = null/undefined sets empty string
    cmp dword [r13 + VAL_TYPE], JVT_NULL
    jne .np_tc_go
    mov qword [rsp + 1032], 0
.np_tc_go:
    mov rdi, r14
    mov esi, r15d
    mov rdx, [rsp + 1024]
    mov rcx, [rsp + 1032]
    call dom_set_text_content
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_characterData]
    mov ecx, 13
    call vm_notify_mutation
    jmp .done

.np_inner:
    mov rdi, [r12 + LV_NAME_PTR]
    mov rsi, [r12 + LV_NAME_LEN]
    lea rdx, [rel s_innerHTML]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .np_val
    ; On <template>, parse innerHTML into the cached DocumentFragment (.content)!
    mov rax, [r14 + DOC_NODES_PTR]
    movsxd rcx, r15d
    shl rcx, 7
    cmp dword [rax + rcx + NODE_TAG_ID], TAG_TEMPLATE
    jne .np_inner_normal
    mov rdi, rbx
    mov esi, r15d
    call es_template_get_frag
    test eax, eax
    js .np_inner_normal
    mov rdi, r14
    mov esi, eax
    mov rdx, [rsp + 1024]
    mov rcx, [rsp + 1032]
    call dom_set_inner_html
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_childList]
    mov ecx, 9
    call vm_notify_mutation
    jmp .done
.np_inner_normal:
    mov rdi, r14
    mov esi, r15d
    mov rdx, [rsp + 1024]
    mov rcx, [rsp + 1032]
    call dom_set_inner_html
    mov rdi, rbx
    mov esi, r15d
    call es_ce_on_connect
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_childList]
    mov ecx, 9
    call vm_notify_mutation
    jmp .done

.np_val:
    mov rdi, [r12 + LV_NAME_PTR]
    mov rsi, [r12 + LV_NAME_LEN]
    lea rdx, [rel s_value]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .np_id
    mov rax, [r14 + DOC_NODES_PTR]
    movsxd rcx, r15d
    shl rcx, 7
    lea rax, [rax + rcx]
    mov rdi, [rax + NODE_INPUT_BUF]
    test rdi, rdi
    jnz .np_val_have_buf
    ; Lazily allocate 256-byte editable buffer for JS-created/cloned <input> elements!
    push rax
    mov rdi, rbx
    mov esi, 256
    call vm_arena_alloc
    mov rdi, rax
    pop rax
    test rdi, rdi
    jz .np_val_attr
    mov [rax + NODE_INPUT_BUF], rdi
.np_val_have_buf:
    mov rdx, [rsp + 1032]
    cmp rdx, 255
    jbe .np_vl_ok
    mov rdx, 255
.np_vl_ok:
    push rax
    push rdx
    mov rsi, [rsp + 1024 + 16]
    call mem_copy
    pop rdx
    pop rax
    mov rdi, [rax + NODE_INPUT_BUF]
    mov byte [rdi + rdx], 0
    mov [rax + NODE_INPUT_LEN], edx
.np_val_attr:
    mov rdi, r14
    mov esi, r15d
    lea rdx, [rel s_value]
    mov ecx, 5
    mov r8, [rsp + 1024]
    mov r9, [rsp + 1032]
    call dom_set_attr
    mov dword [r14 + DOC_DIRTY], 1
    jmp .done

.np_id:
    mov rdi, [r12 + LV_NAME_PTR]
    mov rsi, [r12 + LV_NAME_LEN]
    lea rdx, [rel s_id]
    mov ecx, 2
    call str_eq
    test eax, eax
    jz .np_cls
    mov rdi, r14
    mov esi, r15d
    lea rdx, [rel s_id]
    mov ecx, 2
    mov r8, [rsp + 1024]
    mov r9, [rsp + 1032]
    call dom_set_attr
    mov dword [r14 + DOC_DIRTY], 1
    jmp .done

.np_cls:
    mov rdi, [r12 + LV_NAME_PTR]
    mov rsi, [r12 + LV_NAME_LEN]
    lea rdx, [rel s_className]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .np_es_ext
    mov rdi, r14
    mov esi, r15d
    lea rdx, [rel s_class]
    mov ecx, 5
    mov r8, [rsp + 1024]
    mov r9, [rsp + 1032]
    call dom_set_attr
    mov dword [r14 + DOC_DIRTY], 1
    jmp .done
.np_es_ext:
    ; nodeValue / data / innerText / arbitrary DOM expando properties (Preact/React/htmx!)
    mov rdi, rbx
    mov esi, r15d
    mov rdx, [r12 + LV_NAME_PTR]
    mov rcx, [r12 + LV_NAME_LEN]
    mov r8, r13
    call es_dom_set_prop
    jmp .done

.st_style_prop:
    mov rdi, rbx
    mov rsi, r13
    lea rdx, [rsp + 1024]
    lea rcx, [rsp + 1032]
    call val_to_str

    ; Special-case style.cssText = "..." -> replace style attribute directly!
    cmp qword [r12 + LV_NAME_LEN], 7
    jne .sp_not_csstext
    mov rax, [r12 + LV_NAME_PTR]
    cmp dword [rax], 'cssT'
    jne .sp_not_csstext
    cmp word [rax + 4], 'ex'
    jne .sp_not_csstext
    cmp byte [rax + 6], 't'
    jne .sp_not_csstext
    mov r14, [rbx + VM_DOC]
    mov r15d, [r12 + LV_NODE_IDX]
    mov rdi, r14
    mov esi, r15d
    lea rdx, [rel s_style]
    mov ecx, 5
    mov r8, [rsp + 1024]
    mov r9, [rsp + 1032]
    call dom_set_attr
    mov dword [r14 + DOC_DIRTY], 1
    jmp .done
.sp_not_csstext:
    ; CSSOM: assigning undefined (JVT_NULL, DATA=0) is a no-op; null (DATA=1) removes the property
    cmp dword [r13 + VAL_TYPE], JVT_NULL
    jne .sp_map
    cmp qword [r13 + VAL_DATA], 0
    je .done
    mov qword [rsp + 1032], 0
.sp_map:
    mov rdi, [r12 + LV_NAME_PTR]
    mov rsi, [r12 + LV_NAME_LEN]
    call map_js_style_prop
    mov rdi, [rbx + VM_DOC]
    mov esi, [r12 + LV_NODE_IDX]
    mov rcx, rdx                ; prop_len
    mov rdx, rax                ; prop_ptr
    mov r8, [rsp + 1024]        ; val_ptr
    mov r9, [rsp + 1032]        ; val_len
    call vm_dom_style_update
    jmp .done

.done:
    add rsp, 1088
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; ============================================================================
; Function Execution: js_call_fn(rdi=vm, esi=fn_idx, rdx=args_arr, ecx=argc, r8=out_val)
; Supports 6-arg x86-64 JIT fast path, bound functions, shared lexical scope
; frames, arguments object, rest/default/destructured params, and hoisting!
; ============================================================================
js_call_fn:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; Stack: [rsp..71]=saved VM state, [rsp+72..119]=jit_args[6], [rsp+120]=jit_ret,
    ;        [rsp+128]=fn_ptr, [rsp+136]=saved_cur_scope, [rsp+144]=saved_scope_depth,
    ;        [rsp+160..223]=scratch/tmp_val,
    ;        [rsp+224..235]=saved_async_ctx/susp/step, [rsp+236]=async_res_prom, [rsp+240]=async_ctx_id
    ;        [rsp+272..295]=saved_arrow_this, [rsp+296]=arrow_this_saved
    sub rsp, 304
    mov dword [rsp + 296], 0
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov r14d, ecx
    mov r15, r8

    mov rdi, r15
    call val_set_null

    cmp r12d, 0
    jl .done
    cmp r12d, [rbx + VM_FN_COUNT]
    jae .done
    cmp dword [rbx + VM_CALL_DEPTH], VM_MAX_DEPTH
    jb .depth_ok
    mov rdi, rbx
    lea rsi, [rel err_depth]
    call vm_set_error
    jmp .done

.depth_ok:
    ; Check bound function (fn.bind(thisArg, ...boundArgs))
    imul rax, r12, FN_SIZE
    lea r8, [rbx + VM_FUNCS_OFF + rax]
    test dword [r8 + FN_FLAGS], FN_FLAG_BOUND
    jz .not_bound
    sub rsp, 416                ; merged args[16] (384B) + callee val (24B)
    xor r9d, r9d                ; merged_argc = 0
    mov eax, [r8 + FN_BOUND_ARGS]
    test eax, eax
    js .bnd_call_args
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov ecx, [r11 +  rax + HARR_LEN]
    pop r11
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r10, [r11 +  rax + HARR_DATA]
    pop r11
    xor edx, edx
.bnd_l1:
    cmp edx, ecx
    jae .bnd_call_args
    cmp r9d, 16
    jae .bnd_call_args
    imul rax, r9, VAL_SIZE
    imul r11, rdx, VAL_SIZE
    lea rdi, [rsp + rax]
    lea rsi, [r10 + r11]
    push rcx
    push rdx
    push r8
    push r9
    push r10
    call val_copy
    pop r10
    pop r9
    pop r8
    pop rdx
    pop rcx
    inc r9d
    inc edx
    jmp .bnd_l1
.bnd_call_args:
    xor edx, edx
.bnd_l2:
    cmp edx, r14d
    jae .bnd_invoke
    cmp r9d, 16
    jae .bnd_invoke
    imul rax, r9, VAL_SIZE
    imul r11, rdx, VAL_SIZE
    lea rdi, [rsp + rax]
    lea rsi, [r13 + r11]
    push rdx
    push r8
    push r9
    call val_copy
    pop r9
    pop r8
    pop rdx
    inc r9d
    inc edx
    jmp .bnd_l2
.bnd_invoke:
    mov eax, JVT_FN
    cmp dword [r8 + FN_BOUND_IS_NAT], 0
    je .bnd_t
    mov eax, JVT_NATIVE_FN
.bnd_t:
    mov [rsp + 384 + VAL_TYPE], eax
    mov eax, [r8 + FN_BOUND_TARGET]
    mov [rsp + 384 + VAL_DATA], rax
    mov qword [rsp + 384 + VAL_LEN], 0
    mov rdi, rbx
    lea rsi, [rsp + 384]
    lea rdx, [r8 + FN_BOUND_THIS]
    mov rcx, rsp
    mov r8d, r9d
    mov r9, r15
    call js_call_val
    add rsp, 416
    jmp .done

.not_bound:
    ; Fast-path: pure-ASM W^X x86-64 JIT execution (up to 6 int/bool args, simple global fn)
    cmp dword [rel g_js_jit_enabled], 0
    je .interp_exec
    cmp dword [rbx + VM_THIS_VAL + VAL_TYPE], JVT_NULL
    je .jit_this_ok
    ; Also allow top-level window 'this' for pure numeric JIT functions!
    cmp dword [rbx + VM_THIS_VAL + VAL_TYPE], JVT_HOBJ
    jne .interp_exec
    mov eax, [rbx + VM_WINDOW_OBJ]
    cmp [rbx + VM_THIS_VAL + VAL_DATA], eax
    jne .interp_exec
.jit_this_ok:
    test dword [r8 + FN_FLAGS], FN_FLAG_ASYNC | FN_FLAG_EXPR | FN_FLAG_REST | FN_FLAG_PSRC | FN_FLAG_STRICT | FN_FLAG_ARROW | FN_FLAG_GEN
    jnz .interp_exec
    cmp dword [r8 + FN_ENV_ID], 0
    jge .interp_exec
    cmp r14d, 6
    ja .interp_exec
    xor ecx, ecx
.jit_arg_chk:
    cmp ecx, r14d
    jae .jit_try
    imul rax, rcx, VAL_SIZE
    mov edx, [r13 + rax + VAL_TYPE]
    cmp edx, JVT_INT
    je .jit_arg_ok
    cmp edx, JVT_BOOL
    jne .interp_exec
.jit_arg_ok:
    mov rdx, [r13 + rax + VAL_DATA]
    mov [rsp + 72 + rcx * 8], rdx
    inc ecx
    jmp .jit_arg_chk
.jit_try:
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rsp + 72]
    mov ecx, r14d
    lea r8, [rsp + 120]
    call js_jit_call_fn
    test rax, rax
    jnz .interp_exec
    mov dword [rbx + VM_JIT_USED], 1
    mov dword [rel g_js_jit_used], 1
    mov dword [r15 + VAL_TYPE], JVT_INT
    mov rax, [rsp + 120]
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0
    jmp .done

.interp_exec:
    imul rax, r12, FN_SIZE
    lea r8, [rbx + VM_FUNCS_OFF + rax]
    ; ES6 arrow functions bind lexical `this` from creation time (ignoring caller's `this`)!
    test dword [r8 + FN_FLAGS], FN_FLAG_ARROW
    jz .ie_no_arrow_this
    mov [rsp + 128], r8
    mov dword [rsp + 296], 1
    lea rdi, [rsp + 272]
    lea rsi, [rbx + VM_THIS_VAL]
    call val_copy
    mov r8, [rsp + 128]
    lea rdi, [rbx + VM_THIS_VAL]
    lea rsi, [r8 + FN_BOUND_THIS]
    call val_copy
    mov r8, [rsp + 128]
.ie_no_arrow_this:
    mov rax, [rbx + VM_SRC]
    mov [rsp], rax
    mov rax, [rbx + VM_SRC_LEN]
    mov [rsp + 8], rax
    mov rax, [rbx + VM_POS]
    mov [rsp + 16], rax
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 24], eax
    mov eax, [rbx + VM_CUR_SCOPE]
    mov [rsp + 136], eax
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 32], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 40], rax
    mov rax, [rbx + VM_TOK_INT]
    mov [rsp + 48], rax
    mov eax, [rbx + VM_RETURNING]
    mov [rsp + 56], eax
    mov eax, [rbx + VM_BREAK_FLAG]
    mov [rsp + 60], eax
    mov eax, [rbx + VM_SCOPE_DEPTH]
    mov [rsp + 144], eax
    mov eax, [rel g_vm_strict]
    mov [rsp + 148], eax
    mov eax, [rbx + VM_ASYNC_CTX]
    mov [rsp + 224], eax
    mov eax, [rbx + VM_ASYNC_SUSP]
    mov [rsp + 228], eax
    mov eax, [rbx + VM_ASYNC_STEP]
    mov [rsp + 232], eax
    mov dword [rsp + 236], -1   ; async_res_prom = -1
    mov dword [rsp + 240], -1   ; async_ctx_id = -1
    mov dword [rbx + VM_ASYNC_CTX], -1
    mov dword [rbx + VM_ASYNC_SUSP], 0
    mov dword [rbx + VM_ASYNC_STEP], 0

    inc dword [rbx + VM_CALL_DEPTH]
    inc dword [rbx + VM_SCOPE_DEPTH]

    imul rax, r12, FN_SIZE
    lea r8, [rbx + VM_FUNCS_OFF + rax]
    mov [rsp + 128], r8
    xor eax, eax
    test dword [r8 + FN_FLAGS], FN_FLAG_STRICT
    setnz al
    mov [rel g_vm_strict], eax

    ; If FN_FLAG_GEN: initial call returns Generator object without running body; resume runs body!
    test dword [r8 + FN_FLAGS], FN_FLAG_GEN
    jz .gen_init_done
    mov eax, [rbx + VM_ASYNC_RESUME]
    test eax, eax
    js .gen_fresh_ctx
    mov dword [rbx + VM_ASYNC_RESUME], -1
    mov [rsp + 240], eax        ; ctx_id
    mov [rbx + VM_ASYNC_CTX], eax
    jmp .gen_init_done
.gen_fresh_ctx:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .restore_state
    mov [rsp + 240], eax        ; ctx_id
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 244], eax        ; vals_arr_id
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 248], eax        ; err_arr_id
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 252], eax        ; args_arr_id
    xor ecx, ecx
.gf_copy_args:
    cmp ecx, r14d
    jae .gf_args_done
    push rcx
    imul rax, rcx, VAL_SIZE
    mov rdi, rbx
    mov esi, [rsp + 8 + 252]
    lea rdx, [r13 + rax]
    call vm_harr_push
    pop rcx
    inc ecx
    jmp .gf_copy_args
.gf_args_done:
    ; HOBJ_EXTRA = (state=0 << 32) | fn_idx; HOBJ_EXTRA2 = (args_arr_id << 32) | vals_arr_id
    mov eax, [rsp + 240]
    imul rcx, rax, HOBJ_SIZE
    mov r9d, r12d
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r9
    mov edx, [rsp + 252]
    shl rdx, 32
    mov r9d, [rsp + 244]
    or rdx, r9
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], rdx
    ; Set __proto__ = g_proto_gen
    mov dword [rsp + 160 + VAL_TYPE], JVT_HOBJ
    mov eax, [rel g_proto_gen]
    mov [rsp + 160 + VAL_DATA], rax
    mov qword [rsp + 160 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 240]
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    lea r8, [rsp + 160]
    call vm_hobj_set
    ; Store this_val under "_t", err_arr under "_err"
    mov rdi, rbx
    mov esi, [rsp + 240]
    lea rdx, [rel s_async_t]
    mov ecx, 2
    lea r8, [rbx + VM_THIS_VAL]
    call vm_hobj_set
    mov dword [rsp + 160 + VAL_TYPE], JVT_ARR
    mov eax, [rsp + 248]
    mov [rsp + 160 + VAL_DATA], rax
    mov qword [rsp + 160 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 240]
    lea rdx, [rel s_async_err]
    mov ecx, 4
    lea r8, [rsp + 160]
    call vm_hobj_set
    mov dword [r15 + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 240]
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0
    jmp .restore_state
.gen_init_done:
    mov r8, [rsp + 128]

    ; If FN_FLAG_ASYNC: resume existing ctx (if VM_ASYNC_RESUME >= 0) or allocate fresh ctx + pending result Promise!
    test dword [r8 + FN_FLAGS], FN_FLAG_ASYNC
    jz .async_init_done
    mov eax, [rbx + VM_ASYNC_RESUME]
    test eax, eax
    js .async_fresh_ctx
    mov dword [rbx + VM_ASYNC_RESUME], -1
    mov [rsp + 240], eax        ; ctx_id
    imul rcx, rax, HOBJ_SIZE
    mov rdx, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
    shr rdx, 32
    mov [rsp + 236], edx        ; res_prom
    mov [rbx + VM_ASYNC_CTX], eax
    jmp .async_init_done
.async_fresh_ctx:
    ; Allocate pending result Promise res_prom
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .async_init_done
    mov [rsp + 236], eax        ; res_prom
    imul rcx, rax, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_PROMISE | OBJF_PENDING
    ; Allocate async activation ctx_id
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .async_init_done
    mov [rsp + 240], eax        ; ctx_id
    ; Allocate vals_arr_id (memoized await values)
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 244], eax        ; vals_arr_id
    ; Allocate err_arr_id (parallel rejection flags: 0=ok, 1=rejected)
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 248], eax        ; err_arr_id
    ; Allocate args_arr_id and clone call arguments
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 252], eax        ; args_arr_id
    xor ecx, ecx
.af_copy_args:
    cmp ecx, r14d
    jae .af_args_done
    push rcx
    imul rax, rcx, VAL_SIZE
    mov rdi, rbx
    mov esi, [rsp + 8 + 252]
    lea rdx, [r13 + rax]
    call vm_harr_push
    pop rcx
    inc ecx
    jmp .af_copy_args
.af_args_done:
    ; Store HOBJ_EXTRA = (res_prom << 32) | fn_idx and HOBJ_EXTRA2 = (args_arr_id << 32) | vals_arr_id on ctx_id
    mov eax, [rsp + 240]
    imul rcx, rax, HOBJ_SIZE
    mov edx, [rsp + 236]
    shl rdx, 32
    mov r9d, r12d
    or rdx, r9
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rdx
    mov edx, [rsp + 252]
    shl rdx, 32
    mov r9d, [rsp + 244]
    or rdx, r9
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], rdx
    ; Store this_val on ctx_id under "_t"
    mov rdi, rbx
    mov esi, [rsp + 240]
    lea rdx, [rel s_async_t]
    mov ecx, 2
    lea r8, [rbx + VM_THIS_VAL]
    call vm_hobj_set
    ; Store err_arr_id on ctx_id under "_err"
    mov dword [rsp + 160 + VAL_TYPE], JVT_ARR
    mov eax, [rsp + 248]
    mov [rsp + 160 + VAL_DATA], rax
    mov qword [rsp + 160 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 240]
    lea rdx, [rel s_async_err]
    mov ecx, 4
    lea r8, [rsp + 160]
    call vm_hobj_set
    mov eax, [rsp + 240]
    mov [rbx + VM_ASYNC_CTX], eax
.async_init_done:
    mov r8, [rsp + 128]

    ; Allocate fresh shared lexical function scope whose parent = fn.FN_ENV_ID (or 0)!
    mov esi, [r8 + FN_ENV_ID]
    test esi, esi
    jns .have_par
    xor esi, esi
.have_par:
    mov eax, [rbx + VM_CUR_CTOR]
    mov [rsp + 264], eax        ; saved_cur_ctor
    mov r8, [rsp + 128]
    mov ecx, [r8 + FN_HOME_CLS]
    test ecx, ecx
    jz .no_home_cls
    dec ecx
    mov [rbx + VM_CUR_CTOR], ecx
.no_home_cls:
    mov eax, [rbx + VM_FN_COUNT]
    mov [rsp + 256], eax        ; saved_fn_cnt for non-escaping scope reclamation
    mov rdi, rbx
    mov edx, 1                  ; is_fn_scope = 1
    call vm_scope_new
    mov [rbx + VM_CUR_SCOPE], eax
    mov [rsp + 260], eax        ; my_scope_id

    ; Bind `arguments` array-like HOBJ lazily — ONLY if fn body references "arguments"!
    mov r8, [rsp + 128]
    test dword [r8 + FN_FLAGS], FN_FLAG_ARGS_CHK
    jnz .ba_chk_flag
    or dword [r8 + FN_FLAGS], FN_FLAG_ARGS_CHK
    mov rdi, [r8 + FN_BODY_PTR]
    mov rsi, [r8 + FN_BODY_LEN]
    lea rdx, [rel s_arguments]
    mov ecx, 9
    call str_find_substr
    mov r8, [rsp + 128]
    test rax, rax
    js .bind_params_start
    or dword [r8 + FN_FLAGS], FN_FLAG_USES_ARGS
    jmp .ba_alloc
.ba_chk_flag:
    test dword [r8 + FN_FLAGS], FN_FLAG_USES_ARGS
    jz .bind_params_start
.ba_alloc:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .bind_params_start
    mov [rsp + 152], eax        ; args_obj_id
    mov dword [rsp + 160 + VAL_TYPE], JVT_INT
    mov [rsp + 160 + VAL_DATA], r14
    mov qword [rsp + 160 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_length]
    mov ecx, 6
    lea r8, [rsp + 160]
    call vm_hobj_set
    xor r9d, r9d
.ba_loop:
    cmp r9d, r14d
    jae .ba_decl
    mov rdi, r9
    lea rsi, [rsp + 192]
    push r9
    call i64_to_dec
    mov r9, [rsp]
    imul rcx, r9, VAL_SIZE
    lea r8, [r13 + rcx]
    mov rdi, rbx
    mov esi, [rsp + 8 + 152]
    lea rdx, [rsp + 8 + 192]
    mov rcx, rax
    call vm_hobj_set
    pop r9
    inc r9d
    jmp .ba_loop
.ba_decl:
    mov dword [rsp + 160 + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 152]
    mov [rsp + 160 + VAL_DATA], rax
    mov rdi, rbx
    lea rsi, [rel s_arguments]
    mov edx, 9
    lea rcx, [rsp + 160]
    call vm_decl_var

.bind_params_start:
    mov r8, [rsp + 128]
    ; If function has default/destructured/rest param source, bind via js_bind_param_src!
    test dword [r8 + FN_FLAGS], FN_FLAG_PSRC
    jz .bind_simple_params
    mov rdi, rbx
    mov rsi, [r8 + FN_PARAM_SRC_PTR]
    mov rdx, [r8 + FN_PARAM_SRC_LEN]
    mov rcx, r13
    mov r8d, r14d
    call js_bind_param_src
    jmp .run_body

.bind_simple_params:
    xor r9d, r9d
.bind_params:
    cmp r9d, [r8 + FN_PARAM_COUNT]
    jae .run_body
    ; Check rest param index
    cmp r9d, [r8 + FN_REST_IDX]
    je .bind_rest_param
    imul rax, r9, 16
    lea rsi, [r8 + FN_PARAMS + rax]
    push r8
    push r9
    mov rdi, rsi
    call str_len
    mov rdx, rax
    pop r9
    pop r8
    imul rax, r9, 16
    lea rsi, [r8 + FN_PARAMS + rax]
    cmp r9d, r14d
    jae .param_undef
    imul rax, r9, VAL_SIZE
    lea rcx, [r13 + rax]
    jmp .do_bind
.param_undef:
    lea rcx, [rsp + 160]
    push rsi
    push rdx
    push r8
    push r9
    mov rdi, rcx
    call val_set_null
    pop r9
    pop r8
    pop rdx
    pop rsi
    lea rcx, [rsp + 160]
.do_bind:
    push r8
    push r9
    mov rdi, rbx
    call vm_decl_var
    pop r9
    pop r8
    inc r9d
    jmp .bind_params

.bind_rest_param:
    push r8
    push r9
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov r10d, eax
    pop r9
    pop r8
    mov ecx, r9d
.brp_l:
    cmp ecx, r14d
    jae .brp_set
    push r8
    push r9
    push r10
    push rcx
    imul rax, rcx, VAL_SIZE
    mov rdi, rbx
    mov esi, r10d
    lea rdx, [r13 + rax]
    call vm_harr_push
    pop rcx
    pop r10
    pop r9
    pop r8
    inc ecx
    jmp .brp_l
.brp_set:
    mov dword [rsp + 160 + VAL_TYPE], JVT_ARR
    mov [rsp + 160 + VAL_DATA], r10
    imul rax, r9, 16
    lea rsi, [r8 + FN_PARAMS + rax]
    push r8
    push r9
    mov rdi, rsi
    call str_len
    mov rdx, rax
    pop r9
    pop r8
    imul rax, r9, 16
    lea rsi, [r8 + FN_PARAMS + rax]
    lea rcx, [rsp + 160]
    mov rdi, rbx
    call vm_decl_var

.run_body:
    mov r8, [rsp + 128]
    ; Hoist nested named function declarations inside block function bodies!
    test dword [r8 + FN_FLAGS], FN_FLAG_EXPR
    jnz .no_hoist
    mov rdi, rbx
    mov rsi, [r8 + FN_BODY_PTR]
    mov rdx, [r8 + FN_BODY_LEN]
    call vm_hoist_body
    mov r8, [rsp + 128]
.no_hoist:
    mov rax, [r8 + FN_BODY_PTR]
    mov [rbx + VM_SRC], rax
    mov rax, [r8 + FN_BODY_LEN]
    mov [rbx + VM_SRC_LEN], rax
    mov qword [rbx + VM_POS], 0
    mov dword [rbx + VM_CAN_REGEX], 1
    mov dword [rbx + VM_RETURNING], 0
    mov dword [rbx + VM_BREAK_FLAG], 0
    lea rdi, [rbx + VM_RET_VAL]
    call val_set_null

    mov rdi, rbx
    call js_lex_next
    mov r8, [rsp + 128]
    test dword [r8 + FN_FLAGS], FN_FLAG_EXPR
    jnz .run_arrow_expr

.body_loop:
    cmp dword [rbx + VM_TOK_KIND], TOK_EOF
    je .body_end
    cmp dword [rbx + VM_ERROR], 0
    jne .body_end
    cmp dword [rbx + VM_RETURNING], 0
    jne .body_end
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .body_end
    cmp dword [rbx + VM_BREAK_FLAG], 0
    jne .body_end
    push qword [rbx + VM_POS]
    push qword [rbx + VM_TOK_KIND]
    mov rdi, rbx
    call js_parse_stmt
    pop rcx
    pop rax
    cmp dword [rbx + VM_ERROR], 0
    jne .body_end
    cmp dword [rbx + VM_TOK_KIND], TOK_EOF
    je .body_end
    cmp dword [rbx + VM_RETURNING], 0
    jne .body_end
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .body_end
    cmp dword [rbx + VM_BREAK_FLAG], 0
    jne .body_end
    cmp rax, [rbx + VM_POS]
    jne .body_loop
    cmp ecx, [rbx + VM_TOK_KIND]
    jne .body_loop
    mov rdi, rbx
    lea rsi, [rel err_syntax]
    call vm_set_error
    jmp .body_end

.run_arrow_expr:
    ; Evaluate into stack-local scratch JsVal [rsp+160] so nested arrow calls cannot clobber LHS via VM_RET_VAL!
    mov rdi, rbx
    lea rsi, [rsp + 160]
    call js_parse_expr
    lea rdi, [rbx + VM_RET_VAL]
    lea rsi, [rsp + 160]
    call val_copy
    mov dword [rbx + VM_RETURNING], 1

.body_end:
    cmp dword [rbx + VM_RETURNING], 0
    jne .be_copy_ret
    lea rdi, [rbx + VM_RET_VAL]
    call val_set_null
.be_copy_ret:
    mov rdi, r15
    lea rsi, [rbx + VM_RET_VAL]
    call val_copy

    ; If generator function: record suspended (state=2) vs completed (state=1) on ctx!
    mov r8, [rsp + 128]
    test dword [r8 + FN_FLAGS], FN_FLAG_GEN
    jz .chk_async_end
    mov esi, [rsp + 240]        ; ctx_id
    test esi, esi
    js .restore_state
    imul rcx, rsi, HOBJ_SIZE
    mov eax, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA] ; low 32 = fn_idx
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .gen_susp_end
    ; Completed (return / fell off end / threw): state = 1
    mov rdx, 1
    shl rdx, 32
    or rdx, rax
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rdx
    jmp .restore_state
.gen_susp_end:
    mov dword [rbx + VM_ASYNC_SUSP], 0
    mov rdx, 2
    shl rdx, 32
    or rdx, rax
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rdx
    mov rdi, rbx
    lea rdx, [rel s_gen_y]
    mov ecx, 2
    mov r8, r15
    call vm_hobj_get
    jmp .restore_state

.chk_async_end:
    ; If async function: handle pending suspension, rejection, or fulfillment on res_prom!
    mov r8, [rsp + 128]
    test dword [r8 + FN_FLAGS], FN_FLAG_ASYNC
    jz .restore_state
    mov esi, [rsp + 236]        ; res_prom
    test esi, esi
    js .async_fallback
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .async_suspended
    cmp dword [rbx + VM_ERROR], 2
    je .async_rejected
    ; Fulfill res_prom with VM_RET_VAL
    mov rdi, rbx
    lea rdx, [rbx + VM_RET_VAL]
    xor ecx, ecx
    call vm_promise_settle
    jmp .async_ret_prom
.async_rejected:
    mov dword [rbx + VM_ERROR], 0
    mov rdi, rbx
    mov esi, [rsp + 236]
    lea rdx, [rbx + VM_THROW_VAL]
    mov ecx, 1
    call vm_promise_settle
    jmp .async_ret_prom
.async_suspended:
    mov dword [rbx + VM_ASYNC_SUSP], 0
.async_ret_prom:
    mov dword [r15 + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 236]
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0
    jmp .restore_state
.async_fallback:
    cmp dword [rbx + VM_ERROR], 2
    jne .async_ok
    mov dword [rbx + VM_ERROR], 0
    mov rdi, rbx
    lea rsi, [rbx + VM_THROW_VAL]
    mov rdx, r15
    call vm_promise_make_rejected
    jmp .restore_state
.async_ok:
    mov rdi, rbx
    mov rsi, r15
    mov rdx, r15
    call vm_promise_wrap

.restore_state:
    ; Reclaim non-escaping scopes when zero inner functions/closures were created in this call!
    mov r8, [rsp + 128]
    test dword [r8 + FN_FLAGS], FN_FLAG_ASYNC | FN_FLAG_GEN
    jnz .no_reclaim_scp
    mov eax, [rsp + 256]
    cmp eax, [rbx + VM_FN_COUNT]
    jne .no_reclaim_scp
    mov eax, [rsp + 260]
    test eax, eax
    jle .no_reclaim_scp
    cmp eax, [rbx + VM_SCOPE_COUNT]
    jae .no_reclaim_scp
    mov [rbx + VM_SCOPE_COUNT], eax
.no_reclaim_scp:
    mov eax, [rsp + 264]
    mov [rbx + VM_CUR_CTOR], eax
    dec dword [rbx + VM_CALL_DEPTH]
    mov eax, [rsp + 224]
    mov [rbx + VM_ASYNC_CTX], eax
    mov eax, [rsp + 228]
    mov [rbx + VM_ASYNC_SUSP], eax
    mov eax, [rsp + 232]
    mov [rbx + VM_ASYNC_STEP], eax
    mov eax, [rsp + 148]
    mov [rel g_vm_strict], eax
    mov eax, [rsp + 144]
    mov [rbx + VM_SCOPE_DEPTH], eax
    mov eax, [rsp + 136]
    mov [rbx + VM_CUR_SCOPE], eax
    mov rax, [rsp]
    mov [rbx + VM_SRC], rax
    mov rax, [rsp + 8]
    mov [rbx + VM_SRC_LEN], rax
    mov rax, [rsp + 16]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 24]
    mov [rbx + VM_TOK_KIND], eax
    mov rax, [rsp + 32]
    mov [rbx + VM_TOK_PTR], rax
    mov rax, [rsp + 40]
    mov [rbx + VM_TOK_LEN], rax
    mov rax, [rsp + 48]
    mov [rbx + VM_TOK_INT], rax
    mov eax, [rsp + 56]
    mov [rbx + VM_RETURNING], eax
    mov eax, [rsp + 60]
    mov [rbx + VM_BREAK_FLAG], eax
    cmp dword [rsp + 296], 0
    je .done
    lea rdi, [rbx + VM_THIS_VAL]
    lea rsi, [rsp + 272]
    call val_copy

.done:
    add rsp, 304
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; js_bind_param_src(rdi=vm, rsi=psrc, rdx=plen, rcx=args, r8d=argc)
; Binds parameters supporting defaults (a = expr), rest (...args), and
; destructuring ({a, b: c = 1}, [x, y = 2, ...r])!
; ============================================================================
js_bind_param_src:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64                 ; [rsp..23]=arg_val, [rsp+24]=idx
    mov rbx, rdi
    mov r12, rcx                ; args
    mov r13d, r8d               ; argc
    mov [rbx + VM_SRC], rsi
    mov [rbx + VM_SRC_LEN], rdx
    mov qword [rbx + VM_POS], 0
    mov dword [rbx + VM_CAN_REGEX], 1
    mov qword [rsp + 24], 0

    mov rdi, rbx
    call js_lex_next
.loop:
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_EOF
    je .done
    cmp eax, TOK_RPAREN
    je .done
    cmp dword [rbx + VM_ERROR], 0
    jne .done

    ; Rest parameter: ...name
    cmp eax, TOK_DOTDOTDOT
    jne .chk_destr
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], TOK_IDENT
    jne .done
    mov r14, [rbx + VM_TOK_PTR]
    mov r15, [rbx + VM_TOK_LEN]
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 32], eax
    mov rcx, [rsp + 24]
.rl:
    cmp ecx, r13d
    jae .r_bind
    push rcx
    imul rax, rcx, VAL_SIZE
    mov rdi, rbx
    mov esi, [rsp + 8 + 32]
    lea rdx, [r12 + rax]
    call vm_harr_push
    pop rcx
    inc ecx
    jmp .rl
.r_bind:
    mov dword [rsp + VAL_TYPE], JVT_ARR
    mov eax, [rsp + 32]
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    mov rcx, rsp
    call vm_decl_var
    mov rdi, rbx
    call js_lex_next
    jmp .done

.chk_destr:
    ; Load current arg value (or undefined if idx >= argc)
    mov rdi, rsp
    call val_set_null
    mov rcx, [rsp + 24]
    cmp ecx, r13d
    jae .got_arg
    imul rax, rcx, VAL_SIZE
    mov rdi, rsp
    lea rsi, [r12 + rax]
    call val_copy
.got_arg:
    inc qword [rsp + 24]
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_LBRACE
    je .do_destr
    cmp eax, TOK_LBRACK
    je .do_destr
    cmp eax, TOK_IDENT
    jne .next_c
    mov r14, [rbx + VM_TOK_PTR]
    mov r15, [rbx + VM_TOK_LEN]
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], TOK_ASSIGN
    jne .decl_simple
    mov rdi, rbx
    call js_lex_next
    ; Evaluate default expression ONLY if arg is undefined (JVT_NULL && VAL_DATA==0)
    cmp dword [rsp + VAL_TYPE], JVT_NULL
    jne .skip_def
    cmp qword [rsp + VAL_DATA], 0
    jne .skip_def
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
    jmp .decl_simple
.skip_def:
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    lea rsi, [rsp + 32]
    call js_parse_assign
    mov dword [rbx + VM_SKIPPING], 0
.decl_simple:
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    mov rcx, rsp
    call vm_decl_var
    jmp .next_c

.do_destr:
    mov rdi, rbx
    mov rsi, rsp
    xor edx, edx                ; is_var = 0 (local param)
    call js_bind_pattern
    ; Optional default on destructured param `= {}` (already bound if undefined)
    cmp dword [rbx + VM_TOK_KIND], TOK_ASSIGN
    jne .next_c
    mov rdi, rbx
    call js_lex_next
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    lea rsi, [rsp + 32]
    call js_parse_assign
    mov dword [rbx + VM_SKIPPING], 0

.next_c:
    cmp dword [rbx + VM_TOK_KIND], TOK_COMMA
    jne .loop
    mov rdi, rbx
    call js_lex_next
    jmp .loop

.done:
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Function Literal & Arrow Function Parsers
; ============================================================================

; js_parse_func_lit(rdi=vm, rsi=out_val, edx=allow_name)
js_parse_func_lit:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov rbx, rdi
    mov r12, rsi
    mov [rsp + 40], edx         ; save allow_name (1=decl, 0=expr)
    mov qword [rsp], 0
    mov qword [rsp + 8], 0

    mov rdi, r12
    call val_set_null

    ; Generator function* syntax: consume optional '*'
    mov dword [rsp + 44], 0     ; is_gen = 0
    cmp dword [rbx + VM_TOK_KIND], TOK_STAR
    jne .chk_fname
    mov dword [rsp + 44], 1
    mov rdi, rbx
    call js_lex_next
.chk_fname:
    cmp dword [rbx + VM_TOK_KIND], TOK_IDENT
    jne .params
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 8], rax
    mov rdi, rbx
    call js_lex_next

.params:
    cmp dword [rbx + VM_TOK_KIND], TOK_LPAREN
    jne .bad_fn
    mov rax, [rbx + VM_POS]     ; byte right after '('
    mov [rsp + 32], rax         ; psrc_start
    mov rdi, rbx
    call js_lex_next

    mov eax, [rbx + VM_FN_COUNT]
    cmp eax, VM_MAX_FUNCS
    jae .oom_fn
    mov [rsp + 16], eax
    cmp dword [rbx + VM_SKIPPING], 0
    jne .skip_param_alloc
    inc dword [rbx + VM_FN_COUNT]
    imul rcx, rax, FN_SIZE
    lea r13, [rbx + VM_FUNCS_OFF + rcx]
    mov rdi, r13
    mov esi, FN_SIZE
    call mem_zero
    mov dword [r13 + FN_ENV_ID], -1
    mov dword [r13 + FN_OBJ_ID], -1
    mov dword [r13 + FN_REST_IDX], -1
    mov rdx, [rsp + 8]
    test rdx, rdx
    jz .p_loop
    cmp rdx, 31
    jbe .fn_nl_ok
    mov rdx, 31
.fn_nl_ok:
    mov [r13 + FN_NAME_LEN], edx
    lea rdi, [r13 + FN_NAME]
    mov rsi, [rsp]
    call mem_copy
    jmp .p_loop
.skip_param_alloc:
    xor r13, r13

.p_loop:
    cmp dword [rbx + VM_TOK_KIND], TOK_RPAREN
    je .p_end
    cmp dword [rbx + VM_TOK_KIND], TOK_EOF
    je .bad_fn
    ; Handle complex params: ...rest, {a,b}, [x,y], or a = default
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_DOTDOTDOT
    je .p_complex
    cmp eax, TOK_LBRACE
    je .p_complex
    cmp eax, TOK_LBRACK
    je .p_complex
    cmp eax, TOK_IDENT
    jne .bad_fn
    test r13, r13
    jz .p_adv
    mov eax, [r13 + FN_PARAM_COUNT]
    cmp eax, FN_MAX_PARAMS
    jae .p_adv
    inc dword [r13 + FN_PARAM_COUNT]
    imul rcx, rax, 16
    mov rdx, [rbx + VM_TOK_LEN]
    cmp rdx, 15
    ja .p_complex
    lea rdi, [r13 + FN_PARAMS + rcx]
    mov rsi, [rbx + VM_TOK_PTR]
    push rdi
    push rdx
    call mem_copy
    pop rdx
    pop rdi
    mov byte [rdi + rdx], 0
.p_adv:
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], TOK_ASSIGN
    je .p_complex
    cmp dword [rbx + VM_TOK_KIND], TOK_COMMA
    jne .p_loop
    mov rdi, rbx
    call js_lex_next
    jmp .p_loop

.p_complex:
    ; Scan balanced parens to closing ')' and store raw param source slice for js_bind_param_src!
    mov r8, [rbx + VM_SRC]
    mov r9, [rbx + VM_SRC_LEN]
    mov rax, [rsp + 32]
    mov ecx, 1                  ; paren depth
.pc_sc:
    cmp rax, r9
    jae .bad_fn
    movzx edx, byte [r8 + rax]
    cmp dl, '"'
    je .pc_q
    cmp dl, "'"
    je .pc_q
    cmp dl, '('
    jne .pc_rp
    inc ecx
    inc rax
    jmp .pc_sc
.pc_rp:
    cmp dl, ')'
    jne .pc_i
    dec ecx
    jz .pc_found
.pc_i:
    inc rax
    jmp .pc_sc
.pc_q:
    mov r10b, dl
    inc rax
.pc_ql:
    cmp rax, r9
    jae .bad_fn
    movzx edx, byte [r8 + rax]
    inc rax
    cmp dl, '\'
    jne .pc_qe
    inc rax
    jmp .pc_ql
.pc_qe:
    cmp dl, r10b
    jne .pc_ql
    jmp .pc_sc
.pc_found:
    test r13, r13
    jz .pc_pos
    mov rdx, rax
    sub rdx, [rsp + 32]
    mov rsi, [rsp + 32]
    add rsi, [rbx + VM_SRC]
    push rax
    push rdx
    mov rdi, rbx
    call vm_arena_strdup
    pop rdx
    mov [r13 + FN_PARAM_SRC_PTR], rax
    mov [r13 + FN_PARAM_SRC_LEN], rdx
    or dword [r13 + FN_FLAGS], FN_FLAG_PSRC
    pop rax
.pc_pos:
    inc rax                     ; skip ')'
    mov [rbx + VM_POS], rax
    mov rdi, rbx
    call js_lex_next
    jmp .p_body

.p_end:
    mov rdi, rbx
    mov esi, TOK_RPAREN
    call js_expect
    test eax, eax
    jz .done
.p_body:

    cmp dword [rbx + VM_TOK_KIND], TOK_LBRACE
    jne .bad_fn
    mov r14, [rbx + VM_POS]     ; body start
    mov [rsp + 24], r14
    mov rdi, rbx
    call vm_scan_brace
    test rax, rax
    js .bad_fn
    mov r14, rax                ; index of '}'
    mov rdx, r14
    sub rdx, [rsp + 24]
    lea rax, [r14 + 1]
    mov [rbx + VM_POS], rax

    test r13, r13
    jz .fn_next_tok
    mov rax, [rsp + 24]
    add rax, [rbx + VM_SRC]
    mov [r13 + FN_BODY_PTR], rax
    mov [r13 + FN_BODY_LEN], rdx
    cmp dword [rsp + 44], 0
    je .fn_chk_strict_dir
    or dword [r13 + FN_FLAGS], FN_FLAG_GEN
.fn_chk_strict_dir:
    ; Inherit strict mode or detect "use strict" / 'use strict' directive prologue!
    cmp dword [rel g_vm_strict], 0
    jne .fn_set_strict
    test rax, rax
    jz .fn_strict_done
    mov r8, rax
    mov r9, rdx
.fsc_ws:
    test r9, r9
    jz .fn_strict_done
    mov cl, [r8]
    cmp cl, ' '
    je .fsc_ws_n
    cmp cl, 9
    je .fsc_ws_n
    cmp cl, 10
    je .fsc_ws_n
    cmp cl, 13
    je .fsc_ws_n
    jmp .fsc_chk
.fsc_ws_n:
    inc r8
    dec r9
    jmp .fsc_ws
.fsc_chk:
    cmp r9, 12
    jb .fn_strict_done
    cmp cl, '"'
    je .fsc_q
    cmp cl, "'"
    jne .fn_strict_done
.fsc_q:
    cmp byte [r8 + 11], cl
    jne .fn_strict_done
    cmp dword [r8 + 1], 0x20657375 ; "use "
    jne .fn_strict_done
    cmp dword [r8 + 5], 0x69727473 ; "stri"
    jne .fn_strict_done
    cmp word [r8 + 9], 0x7463      ; "ct"
    jne .fn_strict_done
.fn_set_strict:
    or dword [r13 + FN_FLAGS], FN_FLAG_STRICT
.fn_strict_done:

    ; Capture lexical closure environment if inside a block/function scope!
    mov rdi, rbx
    call vm_capture_env
    mov [r13 + FN_ENV_ID], eax

    mov dword [r12 + VAL_TYPE], JVT_FN
    mov eax, [rsp + 16]
    mov [r12 + VAL_DATA], rax
    mov qword [r12 + VAL_LEN], 0

    cmp dword [rsp + 40], 0     ; only bind name in enclosing scope for declarations!
    je .fn_next_tok
    cmp qword [rsp + 8], 0
    je .fn_next_tok
    mov rdi, rbx
    mov rsi, [rsp]
    mov rdx, [rsp + 8]
    mov rcx, r12
    call vm_decl_var_fn

.fn_next_tok:
    mov rdi, rbx
    call js_lex_next
    jmp .done

.oom_fn:
    mov rdi, rbx
    lea rsi, [rel err_oom]
    call vm_set_error
    jmp .done
.bad_fn:
    mov rdi, rbx
    lea rsi, [rel err_unexpected]
    call vm_set_error
.done:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; js_parse_arrow_body(rdi=vm, rsi=fn_ptr_or_0, edx=fn_idx, rcx=out_val)
; Called right when current token is TOK_ARROW ('=>').
js_parse_arrow_body:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                ; vm
    mov r12, rsi                ; fn_ptr (or 0 if skipping)
    mov r13d, edx               ; fn_idx
    mov r14, rcx                ; out_val

    mov r15, [rbx + VM_POS]     ; byte right after '=>'
    mov rdi, rbx
    call js_lex_next            ; advance to first token of body

    cmp dword [rbx + VM_TOK_KIND], TOK_LBRACE
    je .block_body

    ; Single-expression arrow body: scan from r15 (skipping leading ws)
    mov r8, [rbx + VM_SRC]
    mov r9, [rbx + VM_SRC_LEN]
.ws:
    cmp r15, r9
    jae .scan_e
    cmp byte [r8 + r15], ' '
    ja .scan_e
    inc r15
    jmp .ws
.scan_e:
    mov rdi, rbx
    mov rsi, r15
    call vm_scan_arrow_expr
    mov rdx, rax
    sub rdx, r15                ; body_len
    mov [rbx + VM_POS], rax     ; stop right at delimiter
    test r12, r12
    jz .adv
    mov rax, [rbx + VM_SRC]
    add rax, r15
    mov [r12 + FN_BODY_PTR], rax
    mov [r12 + FN_BODY_LEN], rdx
    or dword [r12 + FN_FLAGS], FN_FLAG_EXPR
    jmp .fin_fn

.block_body:
    mov r15, [rbx + VM_POS]     ; byte right after '{'
    mov rdi, rbx
    call vm_scan_brace
    test rax, rax
    js .bad
    mov rdx, rax
    sub rdx, r15
    inc rax
    mov [rbx + VM_POS], rax
    test r12, r12
    jz .adv
    mov rax, [rbx + VM_SRC]
    add rax, r15
    mov [r12 + FN_BODY_PTR], rax
    mov [r12 + FN_BODY_LEN], rdx

.fin_fn:
    mov rdi, rbx
    call vm_capture_env
    mov [r12 + FN_ENV_ID], eax
    ; ES6 lexical `this`: capture current VM_THIS_VAL into FN_BOUND_THIS!
    or dword [r12 + FN_FLAGS], FN_FLAG_ARROW
    lea rdi, [r12 + FN_BOUND_THIS]
    lea rsi, [rbx + VM_THIS_VAL]
    call val_copy
    mov dword [r14 + VAL_TYPE], JVT_FN
    mov [r14 + VAL_DATA], r13
    mov qword [r14 + VAL_LEN], 0

.adv:
    mov rdi, rbx
    call js_lex_next
    jmp .done
.bad:
    mov rdi, rbx
    lea rsi, [rel err_unexpected]
    call vm_set_error
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Postfix Frame Layout (shared with method helpers below)
; ============================================================================
; (PF_* layout defined near top of file)

; ============================================================================
; Math.* Method Dispatcher: vm_exec_math(rdi=vm, rsi=pf, rdx=out_val)
; Supports: sin, cos, sqrt, floor, ceil, round, abs, min, max, imul
; ============================================================================
vm_exec_math:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, [r12 + PF_MPTR]
    mov r15, [r12 + PF_MLEN]

    ; Check Math.min / Math.max BEFORE argc<1 guard (0 args -> +Inf / -Inf!)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_min]
    mov ecx, 3
    call str_eq
    test eax, eax
    jnz .do_minmax_early
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_max]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .m_argc_chk
    mov ecx, 1
    jmp .mm_go
.do_minmax_early:
    xor ecx, ecx
    jmp .mm_go

.m_argc_chk:
    cmp qword [r12 + PF_ARGC], 1
    jae .m_sin
    ; 0 args for floor/ceil/round/abs/sqrt/sin/cos -> NaN!
    mov rax, [rel f64_nan_vm]
    mov dword [r13 + VAL_TYPE], JVT_FLOAT
    mov [r13 + VAL_DATA], rax
    jmp .done
.m_sin:

    ; Math.sin(x)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_sin]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .m_cos
    lea rdi, [r12 + PF_ARGS]
    call val_to_f64
    movsd [rsp], xmm0
    fld qword [rsp]
    fsin
    fstp qword [rsp]
    mov rax, [rsp]
    mov dword [r13 + VAL_TYPE], JVT_FLOAT
    mov [r13 + VAL_DATA], rax
    jmp .done

.m_cos:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_cos]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .m_sqrt
    lea rdi, [r12 + PF_ARGS]
    call val_to_f64
    movsd [rsp], xmm0
    fld qword [rsp]
    fcos
    fstp qword [rsp]
    mov rax, [rsp]
    mov dword [r13 + VAL_TYPE], JVT_FLOAT
    mov [r13 + VAL_DATA], rax
    jmp .done

.m_sqrt:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_sqrt]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .m_floor
    lea rdi, [r12 + PF_ARGS]
    call val_to_f64
    sqrtsd xmm0, xmm0
    mov dword [r13 + VAL_TYPE], JVT_FLOAT
    movsd [r13 + VAL_DATA], xmm0
    jmp .done

.m_floor:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_floor]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .m_ceil
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_INT
    jne .mf_flt
    mov rax, [r12 + PF_ARGS + VAL_DATA]
    jmp .ret_int
.mf_flt:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    call vm_val_to_num_f64
    ucomisd xmm0, xmm0
    jp .ret_flt_xmm0
    movsd xmm1, xmm0
    andpd xmm1, [rel f64_abs_mask]
    ucomisd xmm1, [rel f64_2p52_vm]
    jae .ret_flt_xmm0
    cvttsd2si rax, xmm0
    cvtsi2sd xmm1, rax
    ucomisd xmm0, xmm1
    jae .ret_int
    dec rax
    jmp .ret_int

.m_ceil:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_ceil]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .m_round
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_INT
    jne .mc_flt
    mov rax, [r12 + PF_ARGS + VAL_DATA]
    jmp .ret_int
.mc_flt:
    lea rdi, [r12 + PF_ARGS]
    call val_to_f64
    cvttsd2si rax, xmm0
    cvtsi2sd xmm1, rax
    ucomisd xmm0, xmm1
    jbe .ret_int
    inc rax
    jmp .ret_int

.m_round:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_round]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .m_abs
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_INT
    jne .mr_flt
    mov rax, [r12 + PF_ARGS + VAL_DATA]
    jmp .ret_int
.mr_flt:
    lea rdi, [r12 + PF_ARGS]
    call val_to_f64
    addsd xmm0, [rel f64_half]
    cvttsd2si rax, xmm0
    cvtsi2sd xmm1, rax
    ucomisd xmm0, xmm1
    jae .ret_int
    dec rax
    jmp .ret_int

.m_abs:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_abs]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .m_imul
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_FLOAT
    je .ma_flt
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    test rax, rax
    jns .ret_int
    neg rax
    jmp .ret_int
.ma_flt:
    movsd xmm0, [r12 + PF_ARGS + VAL_DATA]
    andpd xmm0, [rel f64_abs_mask]
    mov dword [r13 + VAL_TYPE], JVT_FLOAT
    movsd [r13 + VAL_DATA], xmm0
    jmp .done

.m_imul:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_imul]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .m_min
    cmp qword [r12 + PF_ARGC], 2
    jb .done
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    push rax
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    pop rcx
    imul eax, ecx
    movsxd rax, eax
    jmp .ret_int

.m_min:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_min]
    mov ecx, 3
    call str_eq
    test eax, eax
    jnz .do_minmax
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_max]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .done
    mov ecx, 1                  ; is_max = 1
    jmp .mm_go
.do_minmax:
    xor ecx, ecx                ; is_max = 0
.mm_go:
    ; Spec-compliant Math.min / Math.max: coerce EVERY arg left-to-right via ToNumber!
    ; ecx = is_max (0=min, 1=max)
    mov [rsp + 16], ecx         ; save is_max
    cmp qword [r12 + PF_ARGC], 0
    jne .mm_nonempty
    test ecx, ecx
    jnz .mm_0_max
    mov rax, [rel f64_inf_vm]
    jmp .mm_ret_f64_rax
.mm_0_max:
    mov rax, [rel f64_ninf_vm]
.mm_ret_f64_rax:
    mov dword [r13 + VAL_TYPE], JVT_FLOAT
    mov [r13 + VAL_DATA], rax
    jmp .done
.mm_nonempty:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    call vm_val_to_num_f64
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    movsd [rsp], xmm0           ; best
    xor r14d, r14d              ; saw_nan = 0
    ucomisd xmm0, xmm0
    jnp .mm_loop_init
    mov r14d, 1
.mm_loop_init:
    mov r15d, 1
.mmf_l:
    cmp r15, [r12 + PF_ARGC]
    jae .mmf_end
    imul rax, r15, VAL_SIZE
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + rax]
    call vm_val_to_num_f64
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    ucomisd xmm0, xmm0
    jnp .mmf_cmp
    mov r14d, 1
    jmp .mmf_next
.mmf_cmp:
    test r14d, r14d
    jnz .mmf_next
    movsd xmm1, [rsp]
    cmp dword [rsp + 16], 0
    jne .mmf_max
    ucomisd xmm0, xmm1
    jae .mmf_next
    movsd [rsp], xmm0
    jmp .mmf_next
.mmf_max:
    ucomisd xmm0, xmm1
    jbe .mmf_next
    movsd [rsp], xmm0
.mmf_next:
    inc r15
    jmp .mmf_l
.mmf_end:
    test r14d, r14d
    jz .mmf_ok
    mov rax, [rel f64_nan_vm]
    jmp .mm_ret_f64_rax
.mmf_ok:
    movsd xmm0, [rsp]
    ; Return JVT_INT if exact small integer (and not -0.0)
    movq rax, xmm0
    mov rcx, 0x8000000000000000
    cmp rax, rcx
    je .ret_flt_xmm0
    movsd xmm1, xmm0
    andpd xmm1, [rel f64_abs_mask]
    ucomisd xmm1, [rel f64_2p52_vm]
    jae .ret_flt_xmm0
    cvttsd2si rax, xmm0
    cvtsi2sd xmm1, rax
    ucomisd xmm0, xmm1
    jp .ret_flt_xmm0
    jne .ret_flt_xmm0
    jmp .ret_int
.ret_flt_xmm0:
    mov dword [r13 + VAL_TYPE], JVT_FLOAT
    movsd [r13 + VAL_DATA], xmm0
    jmp .done

.ret_int:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
.done:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_val_to_num_f64(rdi=vm, rsi=val) -> xmm0 = ES ToNumber(val)
vm_val_to_num_f64:
    push rbx
    push r12
    sub rsp, 72                 ; [rsp..23]=fn_val, [rsp+24..47]=res_val, [rsp+48..71]=tmp
    mov rbx, rdi
    mov r12, rsi
.retry:
    mov eax, [r12 + VAL_TYPE]
    cmp eax, JVT_FLOAT
    je .f_flt
    cmp eax, JVT_INT
    je .f_int
    cmp eax, JVT_BOOL
    je .f_int
    cmp eax, JVT_NULL
    je .f_null
    cmp eax, JVT_STR
    je .f_str
    cmp eax, JVT_HOBJ
    je .f_hobj
    movsd xmm0, [rel f64_nan_vm]
    jmp .ret
.f_flt:
    movsd xmm0, [r12 + VAL_DATA]
    jmp .ret
.f_int:
    cvtsi2sd xmm0, qword [r12 + VAL_DATA]
    jmp .ret
.f_null:
    cmp qword [r12 + VAL_DATA], 1
    je .f_zero
    movsd xmm0, [rel f64_nan_vm] ; undefined -> NaN
    jmp .ret
.f_zero:
    xorpd xmm0, xmm0
    jmp .ret
.f_str:
    ; Empty / whitespace-only -> 0.0; parseable number -> float; else NaN
    mov rdi, [r12 + VAL_DATA]
    mov rsi, [r12 + VAL_LEN]
.ws_s:
    test rsi, rsi
    jz .f_zero
    mov al, [rdi]
    cmp al, ' '
    je .ws_n
    cmp al, 9
    je .ws_n
    cmp al, 10
    je .ws_n
    cmp al, 13
    je .ws_n
    jmp .f_str_p
.ws_n:
    inc rdi
    dec rsi
    jmp .ws_s
.f_str_p:
    ; Quick check: must start with digit, '+', '-', '.'
    mov al, [rdi]
    cmp al, '-'
    je .f_str_go
    cmp al, '+'
    je .f_str_go
    cmp al, '.'
    je .f_str_go
    cmp al, '0'
    jb .f_str_nan
    cmp al, '9'
    ja .f_str_nan
.f_str_go:
    lea rdx, [rsp + 48]
    call str_to_f64
    movsd xmm0, [rsp + 48]
    jmp .ret
.f_str_nan:
    movsd xmm0, [rel f64_nan_vm]
    jmp .ret
.f_hobj:
    ; Unwrap __prim__ if boxed primitive
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel s_prim_key_vm]
    mov ecx, 8
    lea r8, [rsp + 24]
    call vm_hobj_get_raw
    test eax, eax
    jz .f_hobj_vo
    lea r12, [rsp + 24]
    jmp .retry
.f_hobj_vo:
    ; Try calling obj.valueOf()
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel s_valueOf_vm]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .f_hobj_ts
    cmp dword [rsp + VAL_TYPE], JVT_FN
    je .f_hobj_vo_call
    cmp dword [rsp + VAL_TYPE], JVT_NATIVE_FN
    jne .f_hobj_ts
.f_hobj_vo_call:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 24]
    call js_call_val
    cmp dword [rbx + VM_ERROR], 0
    jne .f_zero
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    je .f_hobj_ts
    lea r12, [rsp + 24]
    jmp .retry
.f_hobj_ts:
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel s_toString]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .f_str_nan
    cmp dword [rsp + VAL_TYPE], JVT_FN
    je .f_hobj_ts_call
    cmp dword [rsp + VAL_TYPE], JVT_NATIVE_FN
    jne .f_str_nan
.f_hobj_ts_call:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 24]
    call js_call_val
    cmp dword [rbx + VM_ERROR], 0
    jne .f_zero
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    je .f_str_nan
    lea r12, [rsp + 24]
    jmp .retry
.ret:
    add rsp, 72
    pop r12
    pop rbx
    ret

; ============================================================================
; String Method Dispatcher: vm_exec_str(rdi=vm, rsi=pf, rdx=out_val)
; Supports: slice, indexOf, split, toUpperCase, toLowerCase, trim, charCodeAt, charAt
; ============================================================================
vm_exec_str:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                 ; [rsp]=p1, [rsp+8]=l1, [rsp+16]=arr_id
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, [r12 + PF_MPTR]
    mov r15, [r12 + PF_MLEN]

    ; Coerce non-string receiver (e.g. new String("hello") or Object(true)) via ToString!
    cmp dword [r12 + PF_OBJ + VAL_TYPE], JVT_STR
    je .str_recv_ok
    cmp dword [r12 + PF_OBJ + VAL_TYPE], JVT_NULL
    jne .str_recv_conv
    mov rdi, rbx
    mov esi, OBJ_TYPEERROR_CTOR
    lea rdx, [rel s_err_null_obj_vm]
    mov ecx, 42
    call es_throw_err
    jmp .done
.str_recv_conv:
    mov rdi, rbx
    lea rsi, [r12 + PF_OBJ]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    mov dword [r12 + PF_OBJ + VAL_TYPE], JVT_STR
    mov rax, [rsp]
    mov [r12 + PF_OBJ + VAL_DATA], rax
    mov rax, [rsp + 8]
    mov [r12 + PF_OBJ + VAL_LEN], rax
.str_recv_ok:

    ; s.slice(a, b)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_slice]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .st_indexof
    mov r8, [r12 + PF_OBJ + VAL_LEN] ; slen
    xor r9, r9                  ; start = 0
    mov r10, r8                 ; end = slen
    cmp qword [r12 + PF_ARGC], 1
    jb .sl_do
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NULL
    jne .sl_a_eval
    cmp qword [r12 + PF_ARGS + VAL_DATA], 0
    je .sl_chk_b
.sl_a_eval:
    push r8
    push r10
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    call vm_val_to_num_f64
    pop r10
    pop r8
    xor eax, eax
    ucomisd xmm0, xmm0
    jp .sl_a_set
    cvttsd2si rax, xmm0
.sl_a_set:
    mov r9, rax
    test r9, r9
    jns .sl_a_pos
    add r9, r8
    jns .sl_a_pos
    xor r9, r9
.sl_a_pos:
    cmp r9, r8
    cmova r9, r8
.sl_chk_b:
    cmp qword [r12 + PF_ARGC], 2
    jb .sl_do
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_NULL
    jne .sl_b_eval
    cmp qword [r12 + PF_ARGS + VAL_SIZE + VAL_DATA], 0
    je .sl_do
.sl_b_eval:
    push r8
    push r9
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    call vm_val_to_num_f64
    pop r9
    pop r8
    xor eax, eax
    ucomisd xmm0, xmm0
    jp .sl_b_set
    cvttsd2si rax, xmm0
.sl_b_set:
    mov r10, rax
    test r10, r10
    jns .sl_b_pos
    add r10, r8
    jns .sl_b_pos
    xor r10, r10
.sl_b_pos:
    cmp r10, r8
    cmova r10, r8
.sl_do:
    mov rdx, r10
    sub rdx, r9
    jns .sl_len_ok
    xor edx, edx
.sl_len_ok:
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    add rsi, r9
    push rdx
    mov rdi, rbx
    call vm_arena_strdup
    pop rcx
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], rcx
    jmp .done

.st_indexof:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_indexOf]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .st_split
    mov rax, -1
    cmp qword [r12 + PF_ARGC], 1
    jb .io_ret
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    xor r8, r8                  ; from = 0
    cmp qword [r12 + PF_ARGC], 2
    jb .io_go
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    call vm_val_to_num_f64
    xor eax, eax
    ucomisd xmm0, xmm0
    jp .io_go
    cvttsd2si rax, xmm0
    test rax, rax
    js .io_go
    mov r8, rax
.io_go:
    mov rsi, [r12 + PF_OBJ + VAL_LEN]
    cmp r8, rsi
    ja .io_neg
    mov rdi, [r12 + PF_OBJ + VAL_DATA]
    add rdi, r8
    sub rsi, r8
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    push r8
    call str_find_substr
    pop r8
    test rax, rax
    js .io_ret
    add rax, r8
    jmp .io_ret
.io_neg:
    mov rax, -1
.io_ret:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .done

.st_split:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_split]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .st_upper
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    mov [rsp + 16], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax

    cmp qword [r12 + PF_ARGC], 1
    jb .sp_whole
    ; Check RegExp separator: get .source + flags (HOBJ_EXTRA) and split via regex_find!
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .sp_str_sep
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .sp_str_sep
    imul rcx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_REGEXP
    jz .sp_str_sep
    mov r10, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA] ; flags
    sub rsp, 48                 ; [rsp..23]=src_val, [rsp+24]=flags, [rsp+32]=m_start, [rsp+36]=m_end
    mov [rsp + 24], r10
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_source]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .sp_re_empty
    cmp dword [rsp + VAL_TYPE], JVT_STR
    jne .sp_re_empty
    mov rax, [rsp + VAL_DATA]
    mov rdx, [rsp + VAL_LEN]
    test rdx, rdx
    jz .sp_re_empty
    cmp rdx, 4
    jne .sp_re_go
    cmp dword [rax], 0x293A3F28 ; "(?:)"
    je .sp_re_empty
.sp_re_go:
    mov r8, [r12 + PF_OBJ + VAL_DATA] ; cur_ptr
    mov r9, [r12 + PF_OBJ + VAL_LEN]  ; rem_len
.sp_re_loop:
    push r8
    push r9
    lea rax, [rsp + 16 + 36]    ; &m_end
    push rax
    mov rdi, [rsp + 24 + VAL_DATA] ; pat_ptr
    mov esi, [rsp + 24 + VAL_LEN]  ; pat_len
    mov rdx, [rsp + 24 + 24]       ; flags
    mov rcx, r8                    ; hay_ptr
    mov r8, r9                     ; hay_len
    lea r9, [rsp + 24 + 32]        ; &m_start
    call regex_find
    add rsp, 8
    pop r9
    pop r8
    test eax, eax
    jz .sp_re_tail
    mov eax, [rsp + 32]         ; m_start
    mov ecx, [rsp + 36]         ; m_end
    test ecx, ecx
    jnz .sp_re_push
    ; Zero-length match at start: advance 1 byte to avoid infinite loop
    test r9, r9
    jz .sp_re_done
    mov eax, 1
    mov ecx, 1
.sp_re_push:
    push rcx
    push r8
    push r9
    push rax
    mov rdi, rbx
    mov rsi, r8
    mov rdx, rax
    call vm_arena_strdup
    pop rcx                     ; slice len
    sub rsp, 32
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov [rsp + VAL_LEN], rcx
    mov rdi, rbx
    mov esi, [rsp + 32 + 24 + 48 + 16] ; arr_id
    mov rdx, rsp
    call vm_harr_push
    add rsp, 32
    pop r9
    pop r8
    pop rcx                     ; m_end
    add r8, rcx
    sub r9, rcx
    jmp .sp_re_loop
.sp_re_tail:
    add rsp, 48
    jmp .sp_tail
.sp_re_done:
    add rsp, 48
    jmp .done
.sp_re_empty:
    add rsp, 48
    mov r8, [r12 + PF_OBJ + VAL_DATA]
    mov r9, [r12 + PF_OBJ + VAL_LEN]
    jmp .sp_chars
.sp_str_sep:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]              ; sep_ptr
    lea rcx, [rsp + 8]          ; sep_len
    call val_to_str
    mov r8, [r12 + PF_OBJ + VAL_DATA] ; cur_ptr
    mov r9, [r12 + PF_OBJ + VAL_LEN]  ; rem_len
    cmp qword [rsp + 8], 0
    je .sp_chars

.sp_loop:
    mov rdi, r8
    mov rsi, r9
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    push r8
    push r9
    call str_find_substr
    pop r9
    pop r8
    test rax, rax
    js .sp_tail
    ; Push slice [r8 .. r8+rax]
    push rax
    push r8
    push r9
    mov rdi, rbx
    mov rsi, r8
    mov rdx, rax
    call vm_arena_strdup
    mov rcx, [rsp + 16]         ; slice len
    sub rsp, 32
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov [rsp + VAL_LEN], rcx
    mov rdi, rbx
    mov esi, [rsp + 32 + 24 + 16] ; arr_id
    mov rdx, rsp
    call vm_harr_push
    add rsp, 32
    pop r9
    pop r8
    pop rax
    add rax, [rsp + 8]          ; advance past sep
    add r8, rax
    sub r9, rax
    jmp .sp_loop

.sp_tail:
    mov rdi, rbx
    mov rsi, r8
    mov rdx, r9
    push r9
    call vm_arena_strdup
    pop rcx
    sub rsp, 32
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov [rsp + VAL_LEN], rcx
    mov rdi, rbx
    mov esi, [rsp + 32 + 16]
    mov rdx, rsp
    call vm_harr_push
    add rsp, 32
    jmp .done

.sp_chars:
    xor r10, r10
.spc_l:
    cmp r10, r9
    jae .done
    push r8
    push r9
    push r10
    mov rdi, rbx
    lea rsi, [r8 + r10]
    mov edx, 1
    call vm_arena_strdup
    sub rsp, 32
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 1
    mov rdi, rbx
    mov esi, [rsp + 32 + 24 + 16]
    mov rdx, rsp
    call vm_harr_push
    add rsp, 32
    pop r10
    pop r9
    pop r8
    inc r10
    jmp .spc_l

.sp_whole:
    mov rdi, rbx
    mov esi, [rsp + 16]
    lea rdx, [r12 + PF_OBJ]
    call vm_harr_push
    jmp .done

.st_upper:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_toUpperCase]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .st_lower
    mov rdi, rbx
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    mov rdx, [r12 + PF_OBJ + VAL_LEN]
    call vm_arena_strdup
    test rax, rax
    jz .done
    mov rcx, [r12 + PF_OBJ + VAL_LEN]
    xor rdx, rdx
.up_l:
    cmp rdx, rcx
    jae .up_d
    mov r8b, [rax + rdx]
    cmp r8b, 'a'
    jb .up_n
    cmp r8b, 'z'
    ja .up_n
    sub r8b, 32
    mov [rax + rdx], r8b
.up_n:
    inc rdx
    jmp .up_l
.up_d:
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], rcx
    jmp .done

.st_lower:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_toLowerCase]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .st_trim
    mov rdi, rbx
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    mov rdx, [r12 + PF_OBJ + VAL_LEN]
    call vm_arena_strdup
    test rax, rax
    jz .done
    mov rcx, [r12 + PF_OBJ + VAL_LEN]
    xor rdx, rdx
.lo_l:
    cmp rdx, rcx
    jae .lo_d
    mov r8b, [rax + rdx]
    cmp r8b, 'A'
    jb .lo_n
    cmp r8b, 'Z'
    ja .lo_n
    add r8b, 32
    mov [rax + rdx], r8b
.lo_n:
    inc rdx
    jmp .lo_l
.lo_d:
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], rcx
    jmp .done

.st_trim:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_trim]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .st_cca
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    mov rdx, [r12 + PF_OBJ + VAL_LEN]
.tr_l:
    test rdx, rdx
    jz .tr_d
    cmp byte [rsi], ' '
    ja .tr_r
    inc rsi
    dec rdx
    jmp .tr_l
.tr_r:
    test rdx, rdx
    jz .tr_d
    cmp byte [rsi + rdx - 1], ' '
    ja .tr_d
    dec rdx
    jmp .tr_r
.tr_d:
    push rdx
    mov rdi, rbx
    call vm_arena_strdup
    pop rcx
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], rcx
    jmp .done

.st_cca:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_charCodeAt]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .st_ca
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .cca_idx
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
.cca_idx:
    cmp rax, [r12 + PF_OBJ + VAL_LEN]
    jae .cca_0
    mov rcx, [r12 + PF_OBJ + VAL_DATA]
    movzx eax, byte [rcx + rax]
    jmp .cca_ret
.cca_0:
    xor eax, eax
.cca_ret:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .done

.st_ca:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_charAt]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .st_match
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .ca_idx
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
.ca_idx:
    cmp rax, [r12 + PF_OBJ + VAL_LEN]
    jae .done
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    add rsi, rax
    mov edx, 1
    mov rdi, rbx
    call vm_arena_strdup
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 1
    jmp .done

.st_match:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_match]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .st_replace
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call vm_str_match
    jmp .done

.st_replace:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_replace]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .st_ext
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call vm_str_replace
    jmp .done
.st_ext:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call es_exec_str_ext

.done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Array Method Dispatcher: vm_exec_arr(rdi=vm, rsi=pf, rdx=out_val)
; Supports: push, pop, join, slice, indexOf
; ============================================================================
vm_exec_arr:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, [r12 + PF_MPTR]
    mov r15, [r12 + PF_MLEN]

    ; arr.push(...)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_push]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .a_pop
    xor r14d, r14d
.ap_l:
    cmp r14, [r12 + PF_ARGC]
    jae .ap_d
    imul rax, r14, VAL_SIZE
    lea rdx, [r12 + PF_ARGS + rax]
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    call vm_harr_push
    inc r14
    jmp .ap_l
.ap_d:
    mov eax, [r12 + PF_OBJ + VAL_DATA]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov eax, [r11 +  rax + HARR_LEN]
    pop r11
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .done

.a_pop:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_pop]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .a_join
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    mov rdx, r13
    call vm_harr_pop
    jmp .done

.a_join:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_join]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .a_slice
    lea rdx, [rel s_comma]
    mov ecx, 1
    cmp qword [r12 + PF_ARGC], 1
    jb .aj_go
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
.aj_go:
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call vm_harr_join
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov rax, [rsp]
    mov [r13 + VAL_DATA], rax
    mov rax, [rsp + 8]
    mov [r13 + VAL_LEN], rax
    jmp .done

.a_slice:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_slice]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .a_map
    mov eax, [r12 + PF_OBJ + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .done
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r8d, [r11 +  rax + HARR_LEN]
    pop r11
    xor r9, r9
    mov r10, r8
    cmp qword [r12 + PF_ARGC], 1
    jb .asl_do
    push r8
    push r10
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    pop r10
    pop r8
    mov r9, rax
    test r9, r9
    jns .asl_a
    add r9, r8
    jns .asl_a
    xor r9, r9
.asl_a:
    cmp r9, r8
    cmova r9, r8
    cmp qword [r12 + PF_ARGC], 2
    jb .asl_do
    push r8
    push r9
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    pop r9
    pop r8
    mov r10, rax
    test r10, r10
    jns .asl_b
    add r10, r8
    jns .asl_b
    xor r10, r10
.asl_b:
    cmp r10, r8
    cmova r10, r8
.asl_do:
    push r9
    push r10
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    pop r10
    pop r9
    test eax, eax
    js .done
    mov r14d, eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
.asl_l:
    cmp r9, r10
    jae .done
    mov eax, [r12 + PF_OBJ + VAL_DATA]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov rdx, [r11 +  rax + HARR_DATA]
    pop r11
    imul rcx, r9, VAL_SIZE
    add rdx, rcx
    push r9
    push r10
    mov rdi, rbx
    mov esi, r14d
    call vm_harr_push
    pop r10
    pop r9
    inc r9
    jmp .asl_l

.a_map:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_map]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .a_filter
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    xor ecx, ecx                ; mode 0 = map
    call vm_arr_hof
    jmp .done

.a_filter:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_filter]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .a_foreach
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, 1                  ; mode 1 = filter
    call vm_arr_hof
    jmp .done

.a_foreach:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_forEach]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .a_ext
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, 2                  ; mode 2 = forEach
    call vm_arr_hof
    jmp .done
.a_ext:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call es_exec_arr_ext

.done:
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; classList Method Dispatcher: vm_exec_classlist(rdi=vm, rsi=pf, rdx=out_val)
; Supports: contains(cls), add(cls), remove(cls), toggle(cls)
; ============================================================================
vm_exec_classlist:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..1023]=new_class_buf, [rsp+1024]=cls_p, [rsp+1032]=cls_l, [rsp+1040]=old_p, [rsp+1048]=old_l, [rsp+1056]=op
    sub rsp, 1072
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    cmp qword [r12 + PF_ARGC], 1
    jb .done

    ; Identify op: 0=contains, 1=add, 2=remove, 3=toggle
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_contains]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .chk_add
    mov dword [rsp + 1056], 0
    jmp .got_op
.chk_add:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_add]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .chk_rem
    mov dword [rsp + 1056], 1
    jmp .got_op
.chk_rem:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_remove]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .chk_tog
    mov dword [rsp + 1056], 2
    jmp .got_op
.chk_tog:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_toggle]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .done
    mov dword [rsp + 1056], 3

.got_op:
    mov dword [rsp + 1060], 0   ; arg_idx = 0
.arg_loop:
    mov eax, [rsp + 1060]
    cmp rax, [r12 + PF_ARGC]
    jae .done
    imul rax, rax, VAL_SIZE
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + rax]
    lea rdx, [rsp + 1024]
    lea rcx, [rsp + 1032]
    call val_to_str
    cmp qword [rsp + 1032], 0
    je .next_arg

    mov qword [rsp + 1040], 0
    mov qword [rsp + 1048], 0
    mov rdi, [rbx + VM_DOC]
    mov esi, [r12 + PF_OBJ + VAL_EXTRA]
    lea rdx, [rel s_class]
    mov ecx, 5
    lea r8, [rsp + 1040]
    lea r9, [rsp + 1048]
    call dom_get_attr

    ; Scan space-delimited tokens in old class string:
    ; Build filtered output (without target cls) into [rsp..1023], track r14d=found, r15=out_len
    xor r14d, r14d              ; found = 0
    xor r15, r15                ; out_len = 0
    mov r8, [rsp + 1040]
    mov r9, [rsp + 1048]
    xor r10, r10                ; pos = 0
.scan:
    cmp r10, r9
    jae .scan_done
    cmp byte [r8 + r10], ' '
    ja .tok_s
    inc r10
    jmp .scan
.tok_s:
    mov r11, r10
.tok_e:
    cmp r10, r9
    jae .tok_chk
    cmp byte [r8 + r10], ' '
    jbe .tok_chk
    inc r10
    jmp .tok_e
.tok_chk:
    mov rcx, r10
    sub rcx, r11                ; tok_len
    push r8
    push r9
    push r10
    push r11
    push rcx
    lea rdi, [r8 + r11]
    mov rsi, rcx
    mov rdx, [rsp + 40 + 1024]
    mov rcx, [rsp + 40 + 1032]
    call str_eq
    pop rcx
    pop r11
    pop r10
    pop r9
    pop r8
    test eax, eax
    jz .keep_tok
    mov r14d, 1
    jmp .scan
.keep_tok:
    lea rax, [r15 + rcx + 2]
    cmp rax, 1020
    ja .scan
    test r15, r15
    jz .kt_cp
    mov byte [rsp + r15], ' '
    inc r15
.kt_cp:
    push r8
    push r9
    push r10
    push rcx
    lea rdi, [rsp + 32 + r15]
    lea rsi, [r8 + r11]
    mov rdx, rcx
    call mem_copy
    pop rcx
    pop r10
    pop r9
    pop r8
    add r15, rcx
    jmp .scan

.scan_done:
    mov eax, [rsp + 1056]
    test eax, eax
    jnz .not_contains
    ; contains -> bool(r14d)
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], r14
    jmp .done

.not_contains:
    cmp eax, 1
    je .do_add
    cmp eax, 2
    je .do_remove
    ; toggle(cls[, force]): if 2nd arg given, force add/remove; else flip
    cmp qword [r12 + PF_ARGC], 2
    jb .tog_flip
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_is_truthy
    test eax, eax
    jz .tog_force_off
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov qword [r13 + VAL_DATA], 1
    test r14d, r14d
    jnz .done
    jmp .append_cls
.tog_force_off:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov qword [r13 + VAL_DATA], 0
    test r14d, r14d
    jz .done
    jmp .commit
.tog_flip:
    test r14d, r14d
    jnz .tog_rem
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov qword [r13 + VAL_DATA], 1
    jmp .append_cls
.tog_rem:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov qword [r13 + VAL_DATA], 0
    jmp .commit

.do_add:
    test r14d, r14d
    jnz .next_arg               ; already present
.append_cls:
    mov rdx, [rsp + 1032]
    lea rax, [r15 + rdx + 2]
    cmp rax, 1020
    ja .next_arg
    test r15, r15
    jz .ac_cp
    mov byte [rsp + r15], ' '
    inc r15
.ac_cp:
    lea rdi, [rsp + r15]
    mov rsi, [rsp + 1024]
    push rdx
    call mem_copy
    pop rdx
    add r15, rdx
    jmp .commit

.do_remove:
    test r14d, r14d
    jz .next_arg

.commit:
    mov rdi, [rbx + VM_DOC]
    mov esi, [r12 + PF_OBJ + VAL_EXTRA]
    lea rdx, [rel s_class]
    mov ecx, 5
    mov r8, rsp
    mov r9, r15
    call dom_set_attr
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
.next_arg:
    mov eax, [rsp + 1056]
    cmp eax, 1                  ; only add (1) & remove (2) loop over multiple args
    je .adv_arg
    cmp eax, 2
    jne .done
.adv_arg:
    inc dword [rsp + 1060]
    jmp .arg_loop

.done:
    add rsp, 1072
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Canvas 2D Method Dispatcher: vm_exec_ctx2d(rdi=vm, rsi=pf, rdx=out_val)
; Supports: fillRect, clearRect, fillText, createImageData, putImageData, putMemoryImage
; ============================================================================
vm_exec_ctx2d:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..71]=3 JsVals (w,h,data), [rsp+72..119]=6 int args
    sub rsp, 128
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, [r12 + PF_MPTR]
    mov r15, [r12 + PF_MLEN]

    ; fillRect(x, y, w, h)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_fillRect]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .c_clear
    cmp qword [r12 + PF_ARGC], 4
    jb .done
    call .load_4_ints
    mov edi, [r12 + PF_OBJ + VAL_DATA]
    mov rsi, [rsp + 72]
    mov rdx, [rsp + 80]
    mov rcx, [rsp + 88]
    mov r8, [rsp + 96]
    call canvas_fill_rect
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    jmp .done

.c_clear:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_clearRect]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .c_text
    cmp qword [r12 + PF_ARGC], 4
    jb .done
    call .load_4_ints
    mov edi, [r12 + PF_OBJ + VAL_DATA]
    mov rsi, [rsp + 72]
    mov rdx, [rsp + 80]
    mov rcx, [rsp + 88]
    mov r8, [rsp + 96]
    call canvas_clear_rect
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    jmp .done

.c_text:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_fillText]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .c_create_img
    cmp qword [r12 + PF_ARGC], 3
    jb .done
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 72]
    lea rcx, [rsp + 80]
    call val_to_str
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    mov [rsp + 88], rax
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 2]
    call val_to_int
    mov [rsp + 96], rax
    mov edi, [r12 + PF_OBJ + VAL_DATA]
    mov rsi, [rsp + 72]
    mov rdx, [rsp + 80]
    mov rcx, [rsp + 88]
    mov r8, [rsp + 96]
    call canvas_fill_text
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    jmp .done

.c_create_img:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_createImageData]
    mov ecx, 15
    call str_eq
    test eax, eax
    jz .c_put_img
    cmp qword [r12 + PF_ARGC], 2
    jb .done
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    mov [rsp + 72], rax         ; w
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    mov [rsp + 80], rax         ; h
    mov r8, [rsp + 72]
    mov r9, [rsp + 80]
    cmp r8, 1
    jl .done
    cmp r9, 1
    jl .done
    cmp r8, 4096
    ja .done
    cmp r9, 4096
    ja .done
    imul r8, r9
    shl r8, 2                   ; byte_len = w * h * 4
    mov [rsp + 88], r8
    cmp r8, 16384
    ja .ci_mmap
    mov rdi, rbx
    mov rsi, r8
    call vm_arena_alloc
    test rax, rax
    jz .done
    push rax
    mov rdi, rax
    mov rsi, [rsp + 88 + 8]
    call mem_zero
    pop rax
    jmp .ci_obj
.ci_mmap:
    mov rdi, rbx
    mov rsi, r8
    call vm_mmap_alloc
    test rax, rax
    jz .done
.ci_obj:
    mov [rsp + 96], rax         ; data_ptr
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    ; width
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov rax, [rsp + 72]
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_width]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_set
    ; height
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov rax, [rsp + 80]
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_height]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set
    ; data
    mov dword [rsp + VAL_TYPE], JVT_BYTES
    mov rax, [rsp + 96]
    mov [rsp + VAL_DATA], rax
    mov rax, [rsp + 88]
    mov [rsp + VAL_LEN], rax
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_data]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .done

.c_put_img:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_putImageData]
    mov ecx, 12
    call str_eq
    test eax, eax
    jz .c_put_mem
    cmp qword [r12 + PF_ARGC], 3
    jb .done
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .done
    mov r14d, [r12 + PF_ARGS + VAL_DATA]
    ; Fetch width, height, data
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_width]
    mov ecx, 5
    lea r8, [rsp]
    call vm_hobj_get
    test eax, eax
    jz .done
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_height]
    mov ecx, 6
    lea r8, [rsp + 24]
    call vm_hobj_get
    test eax, eax
    jz .done
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_data]
    mov ecx, 4
    lea r8, [rsp + 48]
    call vm_hobj_get
    test eax, eax
    jz .done
    cmp dword [rsp + 48 + VAL_TYPE], JVT_BYTES
    jne .done
    mov rdi, rsp
    call val_to_int
    mov [rsp + 72], rax         ; w
    lea rdi, [rsp + 24]
    call val_to_int
    mov [rsp + 80], rax         ; h
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    mov [rsp + 88], rax         ; dx
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 2]
    call val_to_int
    mov [rsp + 96], rax         ; dy
    ; Bounds check: w * h * 4 <= data.len
    mov rax, [rsp + 72]
    cmp rax, 1
    jl .done
    mov rcx, [rsp + 80]
    cmp rcx, 1
    jl .done
    imul rax, rcx
    shl rax, 2
    cmp rax, [rsp + 48 + VAL_LEN]
    ja .done
    mov edi, [r12 + PF_OBJ + VAL_DATA]
    mov rsi, [rsp + 48 + VAL_DATA]
    mov rdx, [rsp + 72]
    mov rcx, [rsp + 80]
    mov r8, [rsp + 88]
    mov r9, [rsp + 96]
    call canvas_put_rgba
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    jmp .done

.c_put_mem:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_putMemoryImage]
    mov ecx, 14
    call str_eq
    test eax, eax
    jz .done
    cmp qword [r12 + PF_ARGC], 6
    jb .done
    ; arg0: JVT_WASM (or HOBJ with exports)
    xor r14, r14
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_WASM
    jne .pm_hobj
    mov r14, [r12 + PF_ARGS + VAL_DATA]
    jmp .pm_have
.pm_hobj:
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .done
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    lea rdx, [rel s_exports]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .done
    cmp dword [rsp + VAL_TYPE], JVT_WASM
    jne .done
    mov r14, [rsp + VAL_DATA]
.pm_have:
    test r14, r14
    jz .done
    ; Args 1..5 -> off, w, h, dx, dy
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    mov [rsp + 72], rax         ; off
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 2]
    call val_to_int
    mov [rsp + 80], rax         ; w
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 3]
    call val_to_int
    mov [rsp + 88], rax         ; h
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 4]
    call val_to_int
    mov [rsp + 96], rax         ; dx
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 5]
    call val_to_int
    mov [rsp + 104], rax        ; dy

    mov rdi, r14
    lea rsi, [rsp + 112]        ; out_mem_len
    call wasm_get_memory
    test rax, rax
    jz .done
    mov r15, rax                ; mem_ptr
    mov r8, [rsp + 72]          ; off
    test r8, r8
    js .done
    mov r9, [rsp + 80]          ; w
    mov r10, [rsp + 88]         ; h
    cmp r9, 1
    jl .done
    cmp r10, 1
    jl .done
    imul r9, r10
    shl r9, 2
    add r9, r8
    cmp r9, [rsp + 112]
    ja .done
    mov edi, [r12 + PF_OBJ + VAL_DATA]
    lea rsi, [r15 + r8]
    mov rdx, [rsp + 80]
    mov rcx, [rsp + 88]
    mov r8, [rsp + 96]
    mov r9, [rsp + 104]
    call canvas_put_rgba
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    jmp .done

.load_4_ints:
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    mov [rsp + 8 + 72], rax
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    mov [rsp + 8 + 80], rax
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 2]
    call val_to_int
    mov [rsp + 8 + 88], rax
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 3]
    call val_to_int
    mov [rsp + 8 + 96], rax
    ret

.done:
    add rsp, 128
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; WebAssembly Export Call & memorySlice: vm_exec_wasm(rdi=vm, rsi=pf, rdx=out_val)
; ============================================================================
vm_exec_wasm:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    ; [rsp..63]=args_i64[8], [rsp+64]=ret_i64, [rsp+72]=mem_len
    sub rsp, 80
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, [r12 + PF_OBJ + VAL_DATA] ; WasmInstance*
    test r14, r14
    jz .done

    ; Check memorySlice(off, len)
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_memorySlice]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .call_export
    mov rdi, r14
    lea rsi, [rsp + 72]
    call wasm_get_memory
    test rax, rax
    jz .done
    mov r8, rax                 ; mem_ptr
    xor r9, r9                  ; off = 0
    mov r10, [rsp + 72]         ; mem_len
    cmp qword [r12 + PF_ARGC], 1
    jb .ms_ok
    push r8
    push r10
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    pop r10
    pop r8
    mov r9, rax
    test r9, r9
    jns .ms_off_ok
    xor r9, r9
.ms_off_ok:
    cmp r9, r10
    cmova r9, r10
    sub r10, r9                 ; remaining
    cmp qword [r12 + PF_ARGC], 2
    jb .ms_ok
    push r8
    push r9
    push r10
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    pop r10
    pop r9
    pop r8
    test rax, rax
    jns .ms_l_pos
    xor eax, eax
.ms_l_pos:
    cmp rax, r10
    cmovb r10, rax
.ms_ok:
    mov dword [r13 + VAL_TYPE], JVT_BYTES
    lea rax, [r8 + r9]
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r10
    jmp .done

.call_export:
    xor ecx, ecx
.marshal:
    cmp rcx, [r12 + PF_ARGC]
    jae .invoke
    cmp ecx, 8
    jae .invoke
    push rcx
    imul rax, rcx, VAL_SIZE
    lea rdi, [r12 + PF_ARGS + rax]
    call val_to_int
    pop rcx
    mov [rsp + rcx * 8], rax
    inc ecx
    jmp .marshal

.invoke:
    mov qword [rsp + 64], 0
    mov rdi, r14
    mov rsi, [r12 + PF_MPTR]
    mov rdx, [r12 + PF_MLEN]
    mov rcx, rsp
    mov r8, [r12 + PF_ARGC]
    lea r9, [rsp + 64]
    call wasm_call_export
    test rax, rax
    js .done
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov rax, [rsp + 64]
    mov [r13 + VAL_DATA], rax

.done:
    add rsp, 80
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; fetch(url) Built-in: vm_exec_fetch(rdi=vm, rsi=pf, rdx=out_val)
; Resolves URL against DOC_BASE_URL_PTR, calls real http_fetch (TLS 1.3 + h2),
; returns Response/Promise HOBJ supporting .ok, .status, .text(), .json(),
; .arrayBuffer(), AND .then(fn)!
; ============================================================================
vm_exec_fetch:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; Stack: [rsp..1343]=HttpResponse, [rsp+1344..2367]=resolved_url(1024),
    ;        [rsp+2368]=uptr, [rsp+2376]=ulen, [rsp+2384..2407]=tmp_val,
    ;        [rsp+2408]=http_method, [rsp+2416]=post_ptr, [rsp+2424]=post_len
    sub rsp, 2448
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    ; Zero HttpResponse
    mov rdi, rsp
    mov esi, RESP_SIZE
    call mem_zero

    xor r14d, r14d              ; status = 0
    xor r15, r15                ; body_ptr = 0
    mov qword [rsp + 2376], 0   ; body_len = 0
    mov qword [rsp + 2408], HTTP_GET
    mov qword [rsp + 2416], 0
    mov qword [rsp + 2424], 0

    cmp qword [r12 + PF_ARGC], 1
    jb .mk_resp
    ; Parse optional 2nd argument opts = { method, headers, body }
    cmp qword [r12 + PF_ARGC], 2
    jb .f_url
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_HOBJ
    jne .f_url
    mov esi, [r12 + PF_ARGS + VAL_SIZE + VAL_DATA]
    push rsi
    mov rdi, rbx
    lea rdx, [rel s_method]
    mov ecx, 6
    lea r8, [rsp + 8 + 2384]
    call vm_hobj_get
    test eax, eax
    jz .f_opt_body
    mov rdi, rbx
    lea rsi, [rsp + 8 + 2384]
    lea rdx, [rsp + 8 + 2368]
    lea rcx, [rsp + 8 + 2376]
    call val_to_str
    mov rdi, [rsp + 8 + 2368]
    mov rsi, [rsp + 8 + 2376]
    lea rdx, [rel s_POST]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jz .f_opt_body
    mov qword [rsp + 8 + 2408], HTTP_POST
.f_opt_body:
    pop rsi
    mov rdi, rbx
    lea rdx, [rel s_body]
    mov ecx, 4
    lea r8, [rsp + 2384]
    call vm_hobj_get
    test eax, eax
    jz .f_url
    mov eax, [rsp + 2384 + VAL_TYPE]
    cmp eax, JVT_NULL
    je .f_url
    cmp eax, JVT_BYTES
    je .f_body_raw
    cmp eax, JVT_STR
    je .f_body_raw
    mov rdi, rbx
    lea rsi, [rsp + 2384]
    lea rdx, [rsp + 2416]
    lea rcx, [rsp + 2424]
    call val_to_str
    jmp .f_url
.f_body_raw:
    mov rax, [rsp + 2384 + VAL_DATA]
    mov [rsp + 2416], rax
    mov rax, [rsp + 2384 + VAL_LEN]
    mov [rsp + 2424], rax

.f_url:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 2368]
    lea rcx, [rsp + 2376]
    call val_to_str

    ; Resolve URL if DOC_BASE_URL_PTR != 0
    mov rax, [rbx + VM_DOC]
    mov rdi, [rax + DOC_BASE_URL_PTR]
    test rdi, rdi
    jz .raw_url
    mov rsi, [rsp + 2368]
    mov rdx, [rsp + 2376]
    lea rcx, [rsp + 1344]
    mov r8d, 1024
    call url_resolve
    lea rdi, [rsp + 1344]
    mov rsi, rax
    jmp .do_http
.raw_url:
    mov rdi, [rsp + 2368]
    mov rsi, [rsp + 2376]
.do_http:
    mov rdx, [rsp + 2408]
    mov rcx, [rsp + 2416]
    mov r8, [rsp + 2424]
    mov r9, rsp
    call http_fetch
    mov r14d, [rsp + RESP_STATUS]
    mov rcx, [rsp + RESP_BODY_LEN]
    mov [rsp + 2376], rcx
    test rcx, rcx
    jz .free_http
    ; Copy response body into VM-owned arena or tracked mmap
    cmp rcx, 65536
    ja .body_mmap
    mov rdi, rbx
    lea rsi, [rcx + 1]
    call vm_arena_alloc
    jmp .body_cp
.body_mmap:
    mov rdi, rbx
    lea rsi, [rcx + 1]
    call vm_mmap_alloc
.body_cp:
    test rax, rax
    jz .free_http
    mov r15, rax
    mov rdi, r15
    mov rsi, [rsp + RESP_BODY_PTR]
    mov rdx, [rsp + RESP_BODY_LEN]
    call mem_copy
    mov rcx, [rsp + RESP_BODY_LEN]
    mov byte [r15 + rcx], 0
.free_http:
    mov rdi, rsp
    call http_response_free

.mk_resp:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov ecx, eax
    imul rdx, rcx, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rdx + HOBJ_FLAGS], OBJF_PROMISE | OBJF_RESPONSE | OBJF_SELF_RESOLVE
    mov [rbx + VM_OBJS_OFF + rdx + HOBJ_EXTRA], r15
    mov rax, [rsp + 2376]
    mov [rbx + VM_OBJS_OFF + rdx + HOBJ_EXTRA2], rax
    push rcx

    ; status
    mov dword [rsp + 8 + 2384 + VAL_TYPE], JVT_INT
    mov [rsp + 8 + 2384 + VAL_DATA], r14
    mov rdi, rbx
    mov esi, ecx
    lea rdx, [rel s_status]
    mov ecx, 6
    lea r8, [rsp + 8 + 2384]
    call vm_hobj_set

    ; ok = (status >= 200 && status < 300)
    xor eax, eax
    cmp r14d, 200
    jb .set_ok
    cmp r14d, 300
    jae .set_ok
    mov eax, 1
.set_ok:
    mov dword [rsp + 8 + 2384 + VAL_TYPE], JVT_BOOL
    mov [rsp + 8 + 2384 + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp]
    lea rdx, [rel s_ok]
    mov ecx, 2
    lea r8, [rsp + 8 + 2384]
    call vm_hobj_set

    pop rax
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax

.done:
    add rsp, 2448
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; WebAssembly.instantiate(bytes | array | url): vm_exec_wasm_inst(rdi=vm, rsi=pf, rdx=out_val)
; ============================================================================
vm_exec_wasm_inst:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=tmp_val, [rsp+24..47]=fetch_out, [rsp+48]=bytes_ptr, [rsp+56]=bytes_len
    sub rsp, 64
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    cmp qword [r12 + PF_ARGC], 1
    jb .fail

    mov eax, [r12 + PF_ARGS + VAL_TYPE]
    cmp eax, JVT_BYTES
    je .from_bytes
    cmp eax, JVT_ARR
    je .from_arr
    cmp eax, JVT_STR
    je .from_url
    jmp .fail

.from_bytes:
    mov r14, [r12 + PF_ARGS + VAL_DATA]
    mov r15, [r12 + PF_ARGS + VAL_LEN]
    jmp .do_inst

.from_arr:
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .fail
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r8, [r11 +  rax]
    pop r11
    mov r15d, [r8 + HARR_LEN]
    test r15, r15
    jz .fail
    push r8
    mov rdi, rbx
    mov rsi, r15
    call vm_arena_alloc
    pop r8
    test rax, rax
    jz .fail
    mov r14, rax
    xor ecx, ecx
.fa_l:
    cmp rcx, r15
    jae .do_inst
    push rcx
    push r8
    imul rax, rcx, VAL_SIZE
    mov rdi, [r8 + HARR_DATA]
    add rdi, rax
    call val_to_int
    pop r8
    pop rcx
    mov [r14 + rcx], al
    inc rcx
    jmp .fa_l

.from_url:
    ; Reuse vm_exec_fetch to fetch the .wasm bytes
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rsp + 24]
    call vm_exec_fetch
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    jne .fail
    mov eax, [rsp + 24 + VAL_DATA]
    imul rax, HOBJ_SIZE
    mov r14, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA]
    mov r15, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA2]
    test r14, r14
    jz .fail
    test r15, r15
    jz .fail

.do_inst:
    mov rdi, r14
    mov rsi, r15
    call wasm_instantiate
    test rax, rax
    jz .fail
    mov r14, rax                ; WasmInstance*

    ; Track for cleanup in js_vm_free
    mov ecx, [rbx + VM_WASM_COUNT]
    cmp ecx, VM_MAX_WASMS
    jae .mk_objs
    inc dword [rbx + VM_WASM_COUNT]
    mov [rbx + VM_WASMS_OFF + rcx * 8], r14

.mk_objs:
    ; inst_obj = { exports: JVT_WASM(r14) }
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r15d, eax               ; inst_obj_id
    mov dword [rsp + VAL_TYPE], JVT_WASM
    mov [rsp + VAL_DATA], r14
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_exports]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_set

    ; res_obj = { instance: inst_obj } with OBJF_PROMISE | OBJF_SELF_RESOLVE
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov ecx, eax
    imul rdx, rcx, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rdx + HOBJ_FLAGS], OBJF_PROMISE | OBJF_SELF_RESOLVE
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r15
    push rcx
    mov rdi, rbx
    mov esi, ecx
    lea rdx, [rel s_instance]
    mov ecx, 8
    mov r8, rsp
    add r8, 8
    call vm_hobj_set
    pop rax
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    jmp .done

.fail:
    mov rdi, rbx
    lea rsi, [rel err_wasm]
    call vm_set_error
.done:
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Heap Object Method Dispatcher: vm_exec_hobj_method(rdi=vm, rsi=pf, rdx=out_val)
; Handles Promise .then(fn), Response .text()/.json()/.arrayBuffer(), and user JVT_FN props.
; ============================================================================
vm_exec_hobj_method:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=arg_val, [rsp+24..47]=ret_val
    sub rsp, 48
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov eax, [r12 + PF_OBJ + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rax, HOBJ_SIZE
    lea r14, [rbx + VM_OBJS_OFF + rax] ; HOBJ*

    ; Promise .then(onOk, onErr), .catch(onErr), .finally(onFinally)
    test dword [r14 + HOBJ_FLAGS], OBJF_PROMISE
    jz .chk_map
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_then]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .do_prom_then
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_catch]
    mov ecx, 5
    call str_eq
    test eax, eax
    jnz .do_prom_catch
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_finally]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .chk_map
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, 2                  ; mode = 2 (finally)
    call vm_promise_then_catch
    jmp .done
.do_prom_catch:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, 1                  ; mode = 1 (catch)
    call vm_promise_then_catch
    jmp .done
.do_prom_then:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    xor ecx, ecx                ; mode = 0 (then)
    call vm_promise_then_catch
    jmp .done

.chk_map:
    test dword [r14 + HOBJ_FLAGS], OBJF_MAP
    jz .chk_set
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    call vm_exec_map_method
    jmp .done

.chk_set:
    test dword [r14 + HOBJ_FLAGS], OBJF_SET
    jz .chk_regexp
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    call vm_exec_set_method
    jmp .done

.chk_regexp:
    test dword [r14 + HOBJ_FLAGS], OBJF_REGEXP
    jz .chk_urlsp
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    call vm_exec_regexp_method
    jmp .done

.chk_urlsp:
    test dword [r14 + HOBJ_FLAGS], OBJF_URLSP
    jz .chk_formdata
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    call vm_exec_urlsp_method
    jmp .done

.chk_formdata:
    test dword [r14 + HOBJ_FLAGS], OBJF_FORMDATA
    jz .chk_mutobs
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    call vm_exec_formdata_method
    jmp .done

.chk_mutobs:
    test dword [r14 + HOBJ_FLAGS], OBJF_MUTOBS
    jz .chk_resp
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    call vm_exec_mutobs_method
    jmp .done

.chk_resp:
    test dword [r14 + HOBJ_FLAGS], OBJF_AUDIONODE
    jz .chk_resp_real
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    call vm_exec_audionode
    jmp .done
.chk_resp_real:
    test dword [r14 + HOBJ_FLAGS], OBJF_RESPONSE
    jz .user_prop
    ; r.text()
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_text]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .r_json
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov rax, [r14 + HOBJ_EXTRA]
    test rax, rax
    jnz .rt_ok
    lea rax, [rel s_sp]
.rt_ok:
    mov [r13 + VAL_DATA], rax
    mov rax, [r14 + HOBJ_EXTRA2]
    mov [r13 + VAL_LEN], rax
    jmp .done

.r_json:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_json]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .r_ab
    mov rsi, [r14 + HOBJ_EXTRA]
    mov rdx, [r14 + HOBJ_EXTRA2]
    test rsi, rsi
    jz .done
    mov rdi, rbx
    mov rcx, r13
    call json_parse_str
    jmp .done

.r_ab:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_arrayBuffer]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .r_clone
    mov dword [r13 + VAL_TYPE], JVT_BYTES
    mov rax, [r14 + HOBJ_EXTRA]
    mov [r13 + VAL_DATA], rax
    mov rax, [r14 + HOBJ_EXTRA2]
    mov [r13 + VAL_LEN], rax
    jmp .done

.r_clone:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_clone]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .user_prop
    mov rdi, r13
    lea rsi, [r12 + PF_OBJ]
    call val_copy
    jmp .done

.user_prop:
    ; Check Phase 6 HOBJ built-ins (MessagePort, AbortController, Headers, XHR, Event, SW Cache, IDB, WebRTC, Date, Object.prototype)
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    call es_exec_hobj_ext
    test eax, eax
    jnz .done
    ; If this is the global window HOBJ, also support window.addEventListener/removeEventListener/dispatchEvent & global builtins!
    mov eax, [r12 + PF_OBJ + VAL_DATA]
    cmp eax, [rbx + VM_WINDOW_OBJ]
    jne .up_lookup
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_addEventListener]
    mov ecx, 16
    call str_eq
    test eax, eax
    jz .up_w_rem
    mov rdi, rbx
    mov esi, -2                 ; window
    mov rdx, r12
    call es_add_ev_listener
    jmp .done
.up_w_rem:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_removeEvLst_k]
    mov ecx, 19
    call str_eq
    test eax, eax
    jz .up_w_disp
    mov rdi, rbx
    mov esi, -2
    mov rdx, r12
    call es_remove_ev_listener
    jmp .done
.up_w_disp:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_dispatchEvent_k]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .up_lookup
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    mov rdi, rbx
    mov esi, -2
    lea rdx, [r12 + PF_ARGS]
    call es_dispatch_event
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .done
.up_lookup:
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    mov rdx, [r12 + PF_MPTR]
    mov rcx, [r12 + PF_MLEN]
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jnz .up_chk_call
    ; On global window HOBJ, fall back to global built-in functions (window.setTimeout, window.requestAnimationFrame, window.fetch, etc.)!
    mov eax, [r12 + PF_OBJ + VAL_DATA]
    cmp eax, [rbx + VM_WINDOW_OBJ]
    jne .done
    mov rdi, rbx
    mov rsi, [r12 + PF_MPTR]
    mov rdx, [r12 + PF_MLEN]
    mov rcx, rsp
    call vm_resolve_builtin
    cmp dword [rsp + VAL_TYPE], JVT_NULL
    je .done
.up_chk_call:
    cmp dword [rsp + VAL_TYPE], JVT_FN
    je .up_call
    cmp dword [rsp + VAL_TYPE], JVT_NATIVE_FN
    je .up_call
    cmp dword [rsp + VAL_TYPE], JVT_OBJ
    jne .done
.up_call:
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [r12 + PF_OBJ]
    lea rcx, [r12 + PF_ARGS]
    mov r8d, [r12 + PF_ARGC]
    mov r9, r13
    call js_call_val

.done:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Expression Parser: Primary
; ============================================================================
js_parse_primary:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; Stack: [rsp..39]=saved lexer state, [rsp+40..63]=tmp_val, [rsp+64]=kp, [rsp+72]=kl, [rsp+80]=obj_or_arr_id
    sub rsp, 96
    mov rbx, rdi
    mov r12, rsi

.restart:
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov rdi, r12
    call val_set_null

    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_INT
    je .p_int
    cmp eax, TOK_FLOAT
    je .p_float
    cmp eax, TOK_BIGINT
    je .p_bigint
    cmp eax, TOK_STR
    je .p_str
    cmp eax, TOK_TMPL
    je .p_tmpl
    cmp eax, TOK_REGEX
    je .p_regex
    cmp eax, KW_TRUE
    je .p_true
    cmp eax, KW_FALSE
    je .p_false
    cmp eax, KW_NULL
    je .p_js_null
    cmp eax, KW_UNDEFINED
    je .p_null
    cmp eax, KW_NEW
    je .p_new
    cmp eax, KW_THIS
    je .p_this
    cmp eax, KW_SUPER
    je .p_super
    cmp eax, KW_ASYNC
    je .p_async
    cmp eax, TOK_LPAREN
    je .p_paren
    cmp eax, TOK_LBRACE
    je .p_obj_lit
    cmp eax, TOK_LBRACK
    je .p_arr_lit
    cmp eax, KW_FUNCTION
    je .p_func
    cmp eax, KW_CLASS
    je .p_class
    cmp eax, TOK_IDENT
    je .p_ident

    mov rdi, rbx
    lea rsi, [rel err_syntax]
    call vm_set_error
    jmp .done

.p_new:
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], TOK_DOT
    jne .p_new_expr
    ; ES6 `new.target` meta-property!
    mov rdi, rbx
    call js_lex_next            ; consume '.'
    mov rdi, rbx
    call js_lex_next            ; consume 'target'
    mov eax, [rbx + VM_NEW_TARGET]
    test eax, eax
    jns .p_nt_ok
    mov eax, [rbx + VM_CUR_CTOR]
    test eax, eax
    js .done
.p_nt_ok:
    mov dword [r12 + VAL_TYPE], JVT_HOBJ
    mov [r12 + VAL_DATA], rax
    mov qword [r12 + VAL_LEN], 0
    jmp .done
.p_new_expr:
    mov dword [rbx + VM_IN_NEW], 1
    jmp .restart

.p_this:
    mov rdi, r12
    lea rsi, [rbx + VM_THIS_VAL]
    call val_copy
    mov rdi, rbx
    call js_lex_next
    jmp .done

.p_super:
    mov rdi, rbx
    mov rsi, r12
    call vm_call_super
    jmp .done

.p_regex:
    cmp dword [rbx + VM_SKIPPING], 0
    jne .p_rx_adv
    mov rdi, rbx
    mov rsi, [rbx + VM_TOK_PTR]
    mov rdx, [rbx + VM_TOK_LEN]
    mov ecx, [rbx + VM_TOK_INT]
    mov r8, r12
    call vm_regexp_new
.p_rx_adv:
    mov rdi, rbx
    call js_lex_next
    jmp .done

.p_async:
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], KW_FUNCTION
    je .p_async_fn
    ; async (...) => ... or async x => ...
    mov rdi, rbx
    mov rsi, r12
    call js_parse_primary
    cmp dword [r12 + VAL_TYPE], JVT_FN
    jne .done
    mov eax, [r12 + VAL_DATA]
    imul rax, FN_SIZE
    or dword [rbx + VM_FUNCS_OFF + rax + FN_FLAGS], FN_FLAG_ASYNC
    jmp .done
.p_async_fn:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, r12
    xor edx, edx                ; expression: do NOT clobber enclosing scope!
    call js_parse_func_lit
    cmp dword [r12 + VAL_TYPE], JVT_FN
    jne .done
    mov eax, [r12 + VAL_DATA]
    imul rax, FN_SIZE
    or dword [rbx + VM_FUNCS_OFF + rax + FN_FLAGS], FN_FLAG_ASYNC
    jmp .done

.p_int:
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov rax, [rbx + VM_TOK_INT]
    mov [r12 + VAL_DATA], rax
    mov rdi, rbx
    call js_lex_next
    jmp .done

.p_float:
    mov dword [r12 + VAL_TYPE], JVT_FLOAT
    mov rax, [rbx + VM_TOK_INT]
    mov [r12 + VAL_DATA], rax
    mov rdi, rbx
    call js_lex_next
    jmp .done

.p_bigint:
    mov dword [r12 + VAL_TYPE], JVT_BIGINT
    mov rax, [rbx + VM_TOK_INT]
    mov [r12 + VAL_DATA], rax
    mov rdi, rbx
    call js_lex_next
    jmp .done

.p_tmpl:
    mov r13, [rbx + VM_TOK_PTR]
    mov r14, [rbx + VM_TOK_LEN]
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_SKIPPING], 0
    jne .done
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r14
    mov rcx, r12
    call vm_eval_tmpl
    jmp .done

.p_str:
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov rax, [rbx + VM_TOK_PTR]
    mov [r12 + VAL_DATA], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [r12 + VAL_LEN], rax
    mov rdi, rbx
    call js_lex_next
    jmp .done

.p_true:
    mov dword [r12 + VAL_TYPE], JVT_BOOL
    mov qword [r12 + VAL_DATA], 1
    mov rdi, rbx
    call js_lex_next
    jmp .done

.p_false:
    mov dword [r12 + VAL_TYPE], JVT_BOOL
    mov qword [r12 + VAL_DATA], 0
    mov rdi, rbx
    call js_lex_next
    jmp .done

.p_js_null:
    mov rdi, r12
    call val_set_js_null
    mov rdi, rbx
    call js_lex_next
    jmp .done

.p_null:
    mov rdi, rbx
    call js_lex_next
    jmp .done

; --- Object Literal: { key: expr, ...spread, [expr]: val, get/set k() {}, m() {} } ---
.p_obj_lit:
    mov rdi, rbx
    call js_lex_next            ; consume '{'
    mov dword [rsp + 80], -1
    cmp dword [rbx + VM_SKIPPING], 0
    jne .ol_loop
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov [rsp + 80], eax
    mov dword [r12 + VAL_TYPE], JVT_HOBJ
    mov [r12 + VAL_DATA], rax
.ol_loop:
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rbx + VM_TOK_KIND], TOK_RBRACE
    je .ol_end
    cmp dword [rbx + VM_TOK_KIND], TOK_EOF
    je .ol_bad
    ; Object spread: { ...expr }
    cmp dword [rbx + VM_TOK_KIND], TOK_DOTDOTDOT
    je .ol_spread
    ; Computed property key: { [expr]: val }
    cmp dword [rbx + VM_TOK_KIND], TOK_LBRACK
    je .ol_computed
    ; Check contextual `get prop() {}` or `set prop(v) {}`
    cmp dword [rbx + VM_TOK_KIND], TOK_IDENT
    jne .ol_norm_key
    cmp qword [rbx + VM_TOK_LEN], 3
    jne .ol_norm_key
    mov rax, [rbx + VM_TOK_PTR]
    cmp byte [rax], 'g'
    jne .ol_chk_set
    cmp word [rax + 1], 'et'
    je .ol_maybe_acc
.ol_chk_set:
    cmp byte [rax], 's'
    jne .ol_norm_key
    cmp word [rax + 1], 'et'
    jne .ol_norm_key
.ol_maybe_acc:
    ; Save kind (0=get, 1=set) in [rsp+84], check if next token is NOT ':' / ',' / '}' / '('
    xor r15d, r15d
    cmp byte [rax], 's'
    sete r15b
    mov [rsp + 84], r15d
    mov r13, [rbx + VM_TOK_PTR]
    mov r14, [rbx + VM_TOK_LEN]
    mov rdi, rbx
    call js_lex_next
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_COLON
    je .ol_acc_fallback
    cmp eax, TOK_COMMA
    je .ol_acc_fallback
    cmp eax, TOK_RBRACE
    je .ol_acc_fallback
    cmp eax, TOK_LPAREN
    je .ol_acc_fallback
    ; Confirmed getter/setter! Current token is property name
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 64], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 72], rax
    mov rdi, rbx
    call js_lex_next
    ; Parse accessor function `(params) { body }`
    mov rdi, rbx
    lea rsi, [rsp + 40]
    xor edx, edx
    call js_parse_func_lit
    cmp dword [rbx + VM_SKIPPING], 0
    jne .ol_comma
    mov esi, [rsp + 80]
    test esi, esi
    js .ol_comma
    ; Merge with existing JVT_ACCESSOR if present!
    sub rsp, 32
    mov rdi, rbx
    mov edx, [rsp + 32 + 80]
    mov esi, edx
    mov rdx, [rsp + 32 + 64]
    mov rcx, [rsp + 32 + 72]
    mov r8, rsp
    call vm_hobj_get_raw
    test eax, eax
    jz .ol_acc_new
    cmp dword [rsp + VAL_TYPE], JVT_ACCESSOR
    je .ol_acc_upd
.ol_acc_new:
    mov dword [rsp + VAL_TYPE], JVT_ACCESSOR
    mov dword [rsp + VAL_DATA], -1
    mov dword [rsp + VAL_DATA + 4], -1
    mov qword [rsp + VAL_LEN], 0
.ol_acc_upd:
    mov eax, [rsp + 32 + 40 + VAL_DATA] ; fn_idx
    cmp dword [rsp + 32 + 84], 0
    jne .ol_acc_s
    mov [rsp + VAL_DATA], eax
    jmp .ol_acc_st
.ol_acc_s:
    mov [rsp + VAL_DATA + 4], eax
.ol_acc_st:
    mov rdi, rbx
    mov esi, [rsp + 32 + 80]
    mov rdx, [rsp + 32 + 64]
    mov rcx, [rsp + 32 + 72]
    mov r8, rsp
    call vm_hobj_set
    add rsp, 32
    jmp .ol_comma
.ol_acc_fallback:
    mov [rsp + 64], r13
    mov [rsp + 72], r14
    jmp .ol_after_key

.ol_spread:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    lea rsi, [rsp + 40]
    call js_parse_assign
    cmp dword [rbx + VM_SKIPPING], 0
    jne .ol_comma
    mov esi, [rsp + 80]
    test esi, esi
    js .ol_comma
    cmp dword [rsp + 40 + VAL_TYPE], JVT_HOBJ
    jne .ol_comma
    mov eax, [rsp + 40 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .ol_comma
    imul rcx, rax, HOBJ_SIZE
    lea r13, [rbx + VM_OBJS_OFF + rcx]
    xor r14d, r14d
.ols_l:
    cmp r14d, [r13 + HOBJ_PROP_COUNT]
    jae .ol_comma
    imul rax, r14, PROP_SIZE
    mov r10, [r13 + HOBJ_PROPS_PTR]
    mov rdi, rbx
    mov esi, [rsp + 80]
    mov rdx, [r10 + rax + PROP_KEY_PTR]
    mov rcx, [r10 + rax + PROP_KEY_LEN]
    lea r8, [r10 + rax + PROP_VAL]
    call vm_hobj_set
    inc r14d
    jmp .ols_l

.ol_computed:
    mov rdi, rbx
    call js_lex_next            ; consume '['
    mov rdi, rbx
    lea rsi, [rsp + 40]
    call js_parse_expr
    mov rdi, rbx
    mov esi, TOK_RBRACK
    call js_expect
    test eax, eax
    jz .done
    mov rdi, rbx
    lea rsi, [rsp + 40]
    lea rdx, [rsp + 64]
    lea rcx, [rsp + 72]
    call val_to_str
    jmp .ol_after_key

.ol_norm_key:
    ; Key: IDENT, STR, INT, FLOAT (e.g. 1E3 -> "1000"), or any KW_*
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_FLOAT
    je .ol_key_flt
    cmp eax, TOK_STR
    je .ol_key_tok
    cmp eax, TOK_IDENT
    je .ol_key_tok
    cmp eax, TOK_INT
    je .ol_key_tok
    cmp eax, KW_LET
    jb .ol_bad
    cmp eax, KW_AWAIT
    jbe .ol_key_tok
    cmp eax, KW_DO
    jb .ol_bad
    cmp eax, KW_VOID
    ja .ol_bad
.ol_key_tok:
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 64], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 72], rax
    mov rdi, rbx
    call js_lex_next
    jmp .ol_after_key
.ol_key_flt:
    mov dword [rsp + 40 + VAL_TYPE], JVT_FLOAT
    mov rax, [rbx + VM_TOK_INT]
    mov [rsp + 40 + VAL_DATA], rax
    mov qword [rsp + 40 + VAL_LEN], 0
    mov rdi, rbx
    lea rsi, [rsp + 40]
    lea rdx, [rsp + 64]
    lea rcx, [rsp + 72]
    call val_to_str
    mov rdi, rbx
    call js_lex_next
.ol_after_key:
    cmp dword [rbx + VM_TOK_KIND], TOK_COLON
    je .ol_colon
    ; Method shorthand: { foo(a, b) { ... } }
    cmp dword [rbx + VM_TOK_KIND], TOK_LPAREN
    jne .ol_shorthand
    mov rdi, rbx
    lea rsi, [rsp + 40]
    xor edx, edx
    call js_parse_func_lit
    jmp .ol_store
.ol_shorthand:
    ; Shorthand property { x } -> x: x
    lea rdi, [rsp + 40]
    call val_set_null
    cmp dword [rbx + VM_SKIPPING], 0
    jne .ol_store
    mov rdi, rbx
    mov rsi, [rsp + 64]
    mov rdx, [rsp + 72]
    call vm_find_var
    test rax, rax
    jz .ol_store
    lea rdi, [rsp + 40]
    lea rsi, [rax + VAR_VAL]
    call val_copy
    jmp .ol_store
.ol_colon:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    lea rsi, [rsp + 40]
    call js_parse_assign
.ol_store:
    cmp dword [rbx + VM_SKIPPING], 0
    jne .ol_comma
    mov esi, [rsp + 80]
    test esi, esi
    js .ol_comma
    mov rdi, rbx
    mov rdx, [rsp + 64]
    mov rcx, [rsp + 72]
    lea r8, [rsp + 40]
    call vm_hobj_set
.ol_comma:
    cmp dword [rbx + VM_TOK_KIND], TOK_COMMA
    jne .ol_loop
    mov rdi, rbx
    call js_lex_next
    jmp .ol_loop
.ol_end:
    mov rdi, rbx
    call js_lex_next
    jmp .done
.ol_bad:
    mov rdi, rbx
    lea rsi, [rel err_unexpected]
    call vm_set_error
    jmp .done

; --- Array Literal: [expr, ...spread, , expr, ...] ---
.p_arr_lit:
    mov rdi, rbx
    call js_lex_next            ; consume '['
    mov dword [rsp + 80], -1
    cmp dword [rbx + VM_SKIPPING], 0
    jne .al_loop
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    mov [rsp + 80], eax
    mov dword [r12 + VAL_TYPE], JVT_ARR
    mov [r12 + VAL_DATA], rax
.al_loop:
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rbx + VM_TOK_KIND], TOK_RBRACK
    je .al_end
    cmp dword [rbx + VM_TOK_KIND], TOK_EOF
    je .ol_bad
    ; Sparse hole: [, 2]
    cmp dword [rbx + VM_TOK_KIND], TOK_COMMA
    jne .al_chk_spread
    lea rdi, [rsp + 40]
    call val_set_null
    cmp dword [rbx + VM_SKIPPING], 0
    jne .al_comma
    mov esi, [rsp + 80]
    test esi, esi
    js .al_comma
    mov rdi, rbx
    lea rdx, [rsp + 40]
    call vm_harr_push
    jmp .al_comma
.al_chk_spread:
    cmp dword [rbx + VM_TOK_KIND], TOK_DOTDOTDOT
    jne .al_elem
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    lea rsi, [rsp + 40]
    call js_parse_assign
    cmp dword [rbx + VM_SKIPPING], 0
    jne .al_comma
    mov esi, [rsp + 80]
    test esi, esi
    js .al_comma
    mov rdi, rbx
    lea rdx, [rsp + 40]
    call vm_harr_push_spread
    jmp .al_comma
.al_elem:
    mov rdi, rbx
    lea rsi, [rsp + 40]
    call js_parse_assign
    cmp dword [rbx + VM_SKIPPING], 0
    jne .al_comma
    mov esi, [rsp + 80]
    test esi, esi
    js .al_comma
    mov rdi, rbx
    lea rdx, [rsp + 40]
    call vm_harr_push
.al_comma:
    cmp dword [rbx + VM_TOK_KIND], TOK_COMMA
    jne .al_loop
    mov rdi, rbx
    call js_lex_next
    jmp .al_loop
.al_end:
    mov rdi, rbx
    call js_lex_next
    jmp .done

; --- Parenthesized expr OR Arrow function (a, b) => ... ---
.p_paren:
    ; Save lexer state for arrow-function lookahead
    mov rax, [rbx + VM_POS]
    mov [rsp], rax
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 8], eax
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 16], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 24], rax
    mov rax, [rbx + VM_TOK_INT]
    mov [rsp + 32], rax

    mov rdi, rbx
    call js_lex_next            ; consume '('
    ; General arrow-function lookahead: scan balanced (...) and check if followed by '=>'
    xor r13d, r13d              ; r13d = has_complex_params (destructuring/defaults/rest)
    mov r14d, 1                 ; paren depth = 1
    cmp dword [rbx + VM_TOK_KIND], TOK_RPAREN
    je .pa_rp_found
.pa_scan:
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_EOF
    je .pa_not_arrow
    cmp eax, TOK_SEMI
    je .pa_not_arrow
    cmp eax, TOK_LPAREN
    jne .pa_chk_rp
    inc r14d
    mov r13d, 1
    jmp .pa_adv_scan
.pa_chk_rp:
    cmp eax, TOK_RPAREN
    jne .pa_chk_simp
    dec r14d
    jz .pa_rp_found
    jmp .pa_adv_scan
.pa_chk_simp:
    cmp eax, TOK_IDENT
    je .pa_adv_scan
    cmp eax, TOK_COMMA
    je .pa_adv_scan
    mov r13d, 1
.pa_adv_scan:
    mov rdi, rbx
    call js_lex_next
    jmp .pa_scan
.pa_rp_found:
    mov r15, [rbx + VM_POS]     ; byte right after ')' (so param_end = r15 - 1)
    dec r15
    mov rdi, rbx
    call js_lex_next            ; token after ')'
    cmp dword [rbx + VM_TOK_KIND], TOK_ARROW
    jne .pa_not_arrow

    ; Confirmed arrow function! Allocate JsFunc slot
    mov eax, [rbx + VM_FN_COUNT]
    cmp eax, VM_MAX_FUNCS
    jae .pa_oom
    mov r14d, eax               ; fn_idx
    push r15                    ; [rsp]=param_end
    push r13                    ; [rsp+0]=has_complex (after push: [rsp]=has_complex, [rsp+8]=param_end)
    xor r15, r15                ; fn_ptr = 0 if skipping
    cmp dword [rbx + VM_SKIPPING], 0
    jne .pa_skip_alloc
    inc dword [rbx + VM_FN_COUNT]
    imul rcx, rax, FN_SIZE
    lea r15, [rbx + VM_FUNCS_OFF + rcx]
    mov rdi, r15
    mov esi, FN_SIZE
    call mem_zero
    mov dword [r15 + FN_ENV_ID], -1
    mov dword [r15 + FN_OBJ_ID], -1
    mov dword [r15 + FN_REST_IDX], -1
.pa_skip_alloc:
    pop r13                     ; has_complex
    pop rax                     ; param_end
    test r13d, r13d
    jnz .pa_complex_params

    ; Fast path: simple identifier params -> restore right after '(' and collect names
    mov rax, [rsp]
    mov [rbx + VM_POS], rax
    mov rdi, rbx
    call js_lex_next            ; first token after '('
.pa_ploop:
    cmp dword [rbx + VM_TOK_KIND], TOK_RPAREN
    je .pa_pend
    test r15, r15
    jz .pa_padv
    mov eax, [r15 + FN_PARAM_COUNT]
    cmp eax, FN_MAX_PARAMS
    jae .pa_padv
    inc dword [r15 + FN_PARAM_COUNT]
    imul rcx, rax, 16
    mov rdx, [rbx + VM_TOK_LEN]
    cmp rdx, 15
    jbe .pa_plok
    mov rdx, 15
.pa_plok:
    lea rdi, [r15 + FN_PARAMS + rcx]
    mov rsi, [rbx + VM_TOK_PTR]
    push rdi
    push rdx
    call mem_copy
    pop rdx
    pop rdi
    mov byte [rdi + rdx], 0
.pa_padv:
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], TOK_COMMA
    jne .pa_ploop
    mov rdi, rbx
    call js_lex_next
    jmp .pa_ploop
.pa_pend:
    mov rdi, rbx
    call js_lex_next            ; consume ')' -> now on TOK_ARROW
    jmp .pa_body

.pa_complex_params:
    ; Destructured / default / rest arrow params: store raw param slice via FN_FLAG_PSRC!
    ; Note: VM is ALREADY positioned on TOK_ARROW!
    test r15, r15
    jz .pa_body
    mov rdx, rax                ; param_end
    sub rdx, [rsp]              ; param_len = param_end - param_start
    jle .pa_body
    mov rsi, [rbx + VM_SRC]
    add rsi, [rsp]
    push rdx
    mov rdi, rbx
    call vm_arena_strdup
    pop rdx
    mov [r15 + FN_PARAM_SRC_PTR], rax
    mov [r15 + FN_PARAM_SRC_LEN], rdx
    or dword [r15 + FN_FLAGS], FN_FLAG_PSRC

.pa_body:
    mov rdi, rbx
    mov rsi, r15
    mov edx, r14d
    mov rcx, r12
    call js_parse_arrow_body
    jmp .done

.pa_oom:
    mov rdi, rbx
    lea rsi, [rel err_oom]
    call vm_set_error
    jmp .done

.pa_not_arrow:
    ; Restore lexer state and parse normal (expr)
    mov rax, [rsp]
    mov [rbx + VM_POS], rax
    mov dword [rbx + VM_CAN_REGEX], 1
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, r12
    call js_parse_expr
    mov rdi, rbx
    mov esi, TOK_RPAREN
    call js_expect
    jmp .done

.p_func:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, r12
    xor edx, edx                ; expression: do NOT clobber enclosing scope!
    call js_parse_func_lit
    jmp .done

.p_class:
    mov rdi, rbx
    mov rsi, r12
    call js_parse_class_impl
    jmp .done

; --- Identifier OR single-param arrow function `x => ...` ---
.p_ident:
    mov r13, [rbx + VM_TOK_PTR]
    mov r14, [rbx + VM_TOK_LEN]
    mov rdi, rbx
    call js_lex_next

    cmp dword [rbx + VM_TOK_KIND], TOK_ARROW
    jne .not_single_arrow
    ; Single-param arrow function: r13/r14 => ...
    mov eax, [rbx + VM_FN_COUNT]
    cmp eax, VM_MAX_FUNCS
    jae .pa_oom
    mov edx, eax
    xor r15, r15
    cmp dword [rbx + VM_SKIPPING], 0
    jne .sa_body
    inc dword [rbx + VM_FN_COUNT]
    imul rcx, rax, FN_SIZE
    lea r15, [rbx + VM_FUNCS_OFF + rcx]
    push rdx
    mov rdi, r15
    mov esi, FN_SIZE
    call mem_zero
    mov dword [r15 + FN_ENV_ID], -1
    mov dword [r15 + FN_OBJ_ID], -1
    mov dword [r15 + FN_REST_IDX], -1
    mov dword [r15 + FN_PARAM_COUNT], 1
    mov rdx, r14
    cmp rdx, 15
    jbe .sa_pl
    mov rdx, 15
.sa_pl:
    lea rdi, [r15 + FN_PARAMS]
    mov rsi, r13
    push rdx
    call mem_copy
    pop rdx
    mov byte [r15 + FN_PARAMS + rdx], 0
    pop rdx
.sa_body:
    mov rdi, rbx
    mov rsi, r15
    mov rcx, r12
    call js_parse_arrow_body
    jmp .done

.not_single_arrow:
    ; Always record LV_VAR so assignment `x = ...` works even for globals
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_VAR
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r13
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r14
    cmp dword [rbx + VM_SKIPPING], 0
    jne .done

    ; 1. Lexical scope chain FIRST (local vars/params cleanly shadow built-in globals!)
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r14
    call vm_find_var
    test rax, rax
    jz .chk_win_prop
    mov rdi, r12
    lea rsi, [rax + VAR_VAL]
    call val_copy
    jmp .done

.chk_win_prop:
    ; 2. Properties defined on global `window` object (e.g. window.preact, window.React, window.ReactDOM!)
    mov rdi, rbx
    mov esi, [rbx + VM_WINDOW_OBJ]
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call vm_hobj_get_raw
    test eax, eax
    jnz .done

    ; 3. Special numeric globals NaN & Infinity
    cmp r14, 3
    jne .chk_inf_g
    mov rdi, r13
    mov rsi, 3
    lea rdx, [rel s_NaN_kw]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .chk_inf_g
    mov dword [r12 + VAL_TYPE], JVT_FLOAT
    mov rax, 0x7FF8000000000000
    mov [r12 + VAL_DATA], rax
    jmp .done
.chk_inf_g:
    cmp r14, 8
    jne .chk_builtins_g
    mov rdi, r13
    mov rsi, 8
    lea rdx, [rel s_Infinity_kw]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .chk_builtins_g
    mov dword [r12 + VAL_TYPE], JVT_FLOAT
    mov rax, 0x7FF0000000000000
    mov [r12 + VAL_DATA], rax
    jmp .done

.chk_builtins_g:
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r14
    mov rcx, r12
    call vm_resolve_builtin

.done:
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; vm_resolve_builtin(rdi=vm, rsi=name, rdx=len, rcx=out_val) -> eax=1 found, 0 miss
; Resolves built-in global objects/constructors (window/self/globalThis -> VM_WINDOW_OBJ!)
; ============================================================================
vm_resolve_builtin:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r13, rsi
    mov r14, rdx
    mov r12, rcx

    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_document]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .chk_window
    mov eax, OBJ_DOCUMENT
    jmp .ret_b
.chk_window:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_window]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .chk_console
.ret_win:
    mov dword [r12 + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_WINDOW_OBJ]
    mov [r12 + VAL_DATA], rax
    mov qword [r12 + VAL_LEN], 0
    mov eax, 1
    jmp .ret
.chk_console:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_console]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .chk_math
    mov eax, OBJ_CONSOLE
    jmp .ret_b
.chk_math:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_Math]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .chk_json
    mov eax, OBJ_MATH
    jmp .ret_b
.chk_json:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_JSON]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .chk_wasm
    mov eax, OBJ_JSON
    jmp .ret_b
.chk_wasm:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_WebAssembly]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .chk_fetch
    mov eax, OBJ_WASM_NS
    jmp .ret_b
.chk_fetch:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_fetch]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .chk_setto
    mov eax, OBJ_FETCH_FN
    jmp .ret_b
.chk_setto:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_setTimeout]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .chk_raf
    mov eax, OBJ_SETTIMEOUT_FN
    jmp .ret_b
.chk_raf:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_raf]
    mov ecx, 21
    call str_eq
    test eax, eax
    jz .chk_pint
    mov eax, OBJ_RAF_FN
    jmp .ret_b
.chk_pint:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_parseInt]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .chk_pflt
    mov eax, OBJ_PARSEINT_FN
    jmp .ret_b
.chk_pflt:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_parseFloat]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .chk_u8
    mov eax, OBJ_PARSEFLOAT_FN
    jmp .ret_b
.chk_u8:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_Uint8Array]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .chk_jb
    mov eax, OBJ_UINT8ARRAY_CTOR
    jmp .ret_b
.chk_jb:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_jit_bench_fn]
    mov ecx, 18
    call str_eq
    test eax, eax
    jz .chk_ls
    mov eax, OBJ_JIT_BENCH
    jmp .ret_b
.chk_ls:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_localStorage]
    mov ecx, 12
    call str_eq
    test eax, eax
    jz .chk_ws
    mov eax, OBJ_LOCALSTORAGE
    jmp .ret_b
.chk_ws:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_WebSocket]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .chk_ac
    mov eax, OBJ_WEBSOCKET_CTOR
    jmp .ret_b
.chk_ac:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_AudioContext]
    mov ecx, 12
    call str_eq
    test eax, eax
    jz .chk_oac
    mov eax, OBJ_AUDIOCTX_CTOR
    jmp .ret_b
.chk_oac:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_OfflineAudioCtx]
    mov ecx, 19
    call str_eq
    test eax, eax
    jz .chk_p5
    mov eax, OBJ_OFFLINEAUDIO_CT
    jmp .ret_b
.chk_p5:
    mov rdi, r13
    mov rsi, r14
    call vm_lookup_p5_builtin
    test eax, eax
    jnz .ret_b
    mov rdi, r13
    mov rsi, r14
    call es_lookup_builtin
    test eax, eax
    jz .miss
    cmp eax, OBJ_WINDOW
    je .ret_win
.ret_b:
    mov dword [r12 + VAL_TYPE], JVT_OBJ
    mov [r12 + VAL_DATA], rax
    mov qword [r12 + VAL_LEN], 0
    mov eax, 1
    jmp .ret
.miss:
    xor eax, eax
.ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Helper: vm_harr_push_spread(rdi=vm, esi=dst_arr_id, rdx=iterable_val_ptr)
vm_harr_push_spread:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 32
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov eax, [r13 + VAL_TYPE]
    cmp eax, JVT_ARR
    je .sp_arr
    cmp eax, JVT_STR
    je .sp_str
    cmp eax, JVT_HOBJ
    jne .done
    ; Set spread
    mov eax, [r13 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rcx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_SET
    jz .sp_chk_alen
    mov r14d, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
    jmp .sp_arr_id
.sp_chk_alen:
    ; ES6 Iterable protocol: check obj[Symbol.iterator]() FIRST!
    mov r14d, eax               ; obj_id
    sub rsp, 128                ; [rsp..23]=fn, [rsp+24..47]=iter, [rsp+48..71]=next_fn, [rsp+72..95]=step_res, [rsp+96..119]=tmp
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_sym_iter_vm]
    mov ecx, 23
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .sp_no_sym_iter
    mov eax, [rsp + VAL_TYPE]
    cmp eax, JVT_FN
    je .sp_call_sym_iter
    cmp eax, JVT_NATIVE_FN
    jne .sp_no_sym_iter
.sp_call_sym_iter:
    mov rdi, rbx
    mov rsi, rsp                ; fn_val
    mov rdx, r13                ; this = iterable object
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 24]          ; iter_val
    call js_call_val
    cmp dword [rbx + VM_ERROR], 0
    jne .sp_iter_done
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    jne .sp_iter_done
    mov ecx, 16384              ; safety cap
.sp_iter_l:
    test ecx, ecx
    jz .sp_iter_done
    cmp dword [rbx + VM_ERROR], 0
    jne .sp_iter_done
    push rcx
    mov rdi, rbx
    mov esi, [rsp + 8 + 24 + VAL_DATA]
    lea rdx, [rel s_next_vm]
    mov ecx, 4
    lea r8, [rsp + 8 + 48]
    call vm_hobj_get
    test eax, eax
    jz .sp_iter_brk
    mov eax, [rsp + 8 + 48 + VAL_TYPE]
    cmp eax, JVT_FN
    je .sp_iter_nx
    cmp eax, JVT_NATIVE_FN
    jne .sp_iter_brk
.sp_iter_nx:
    mov rdi, rbx
    lea rsi, [rsp + 8 + 48]     ; next_fn
    lea rdx, [rsp + 8 + 24]     ; this = iter
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 8 + 72]      ; step_res
    call js_call_val
    cmp dword [rbx + VM_ERROR], 0
    jne .sp_iter_brk
    cmp dword [rsp + 8 + 72 + VAL_TYPE], JVT_HOBJ
    jne .sp_iter_brk
    mov rdi, rbx
    mov esi, [rsp + 8 + 72 + VAL_DATA]
    lea rdx, [rel s_done_vm]
    mov ecx, 4
    lea r8, [rsp + 8 + 96]
    call vm_hobj_get
    test eax, eax
    jz .sp_iter_val
    lea rdi, [rsp + 8 + 96]
    call val_is_truthy
    test eax, eax
    jnz .sp_iter_brk
.sp_iter_val:
    lea rdi, [rsp + 8 + 96]
    call val_set_null
    mov rdi, rbx
    mov esi, [rsp + 8 + 72 + VAL_DATA]
    lea rdx, [rel s_value_vm]
    mov ecx, 5
    lea r8, [rsp + 8 + 96]
    call vm_hobj_get
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rsp + 8 + 96]
    call vm_harr_push
    pop rcx
    dec ecx
    jmp .sp_iter_l
.sp_iter_brk:
    pop rcx
.sp_iter_done:
    add rsp, 128
    jmp .done
.sp_no_sym_iter:
    add rsp, 128
    ; Array-like JVT_HOBJ spread (e.g. `...arguments`, `...NodeList`, `...HTMLCollection`)
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_length]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .done
    mov eax, [rsp + VAL_TYPE]
    cmp eax, JVT_INT
    je .sp_al_i
    cmp eax, JVT_FLOAT
    jne .done
.sp_al_i:
    mov rdi, rsp
    call val_to_int
    cmp rax, 0
    jle .done
    cmp rax, 4096
    jbe .sp_al_ok
    mov eax, 4096
.sp_al_ok:
    mov rcx, rax                ; len
    xor edx, edx                ; i = 0
.sp_al_l:
    cmp rdx, rcx
    jae .done
    push rcx
    push rdx
    sub rsp, 32
    mov rdi, rdx
    mov rsi, rsp
    call i64_to_dec
    mov rdi, rbx
    mov esi, r14d
    mov rdx, rsp
    mov rcx, rax
    lea r8, [rsp + 48]          ; outer [rsp] (24B JsVal)
    call vm_hobj_get
    test eax, eax
    jnz .sp_al_push
    lea rdi, [rsp + 48]
    call val_set_null
.sp_al_push:
    add rsp, 32
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rsp + 16]
    call vm_harr_push
    pop rdx
    pop rcx
    inc rdx
    jmp .sp_al_l
.sp_arr:
    mov r14d, [r13 + VAL_DATA]
.sp_arr_id:
    shl r14, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov ecx, [r11 +  r14 + HARR_LEN]
    pop r11
    shr r14, 5
    xor edx, edx
.spa_l:
    cmp edx, ecx
    jae .done
    push rcx
    push rdx
    mov rdi, rbx
    mov esi, r14d
    lea rcx, [rsp + 16]
    call vm_harr_get
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rsp + 16]
    call vm_harr_push
    pop rdx
    pop rcx
    inc edx
    jmp .spa_l
.sp_str:
    mov r14, [r13 + VAL_DATA]
    mov rcx, [r13 + VAL_LEN]
    xor edx, edx
.sps_l:
    cmp rdx, rcx
    jae .done
    push rcx
    push rdx
    mov rdi, rbx
    lea rsi, [r14 + rdx]
    mov edx, 1
    call vm_arena_strdup
    mov dword [rsp + 16 + VAL_TYPE], JVT_STR
    mov [rsp + 16 + VAL_DATA], rax
    mov qword [rsp + 16 + VAL_LEN], 1
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rsp + 16]
    call vm_harr_push
    pop rdx
    pop rcx
    inc rdx
    jmp .sps_l
.done:
    add rsp, 32
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Helper: vm_eval_tmpl(rdi=vm, rsi=raw_ptr, rdx=raw_len, rcx=out_val)
; Evaluates template literal `text ${expr} text` dynamically!
vm_eval_tmpl:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 1184               ; [rsp..1023]=out_buf, [rsp+1024..1119]=saved lexer, [rsp+1120..1167]=tmp
    mov rbx, rdi
    mov r12, rsi                ; raw_ptr
    mov r13, rdx                ; raw_len
    mov [rsp + 1168], rcx       ; out_val
    xor r14, r14                ; raw_pos
    xor r15, r15                ; out_len

.loop:
    cmp r14, r13
    jae .fin
    movzx eax, byte [r12 + r14]
    cmp al, '\'
    jne .chk_interp
    inc r14
    cmp r14, r13
    jae .fin
    movzx eax, byte [r12 + r14]
    inc r14
    cmp al, 'n'
    jne .te_t
    mov al, 10
    jmp .emit_c
.te_t:
    cmp al, 't'
    jne .te_r
    mov al, 9
    jmp .emit_c
.te_r:
    cmp al, 'r'
    jne .emit_c
    mov al, 13
.emit_c:
    cmp r15, 1020
    jae .loop
    mov [rsp + r15], al
    inc r15
    jmp .loop

.chk_interp:
    cmp al, '$'
    jne .lit_c
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .lit_c
    cmp byte [r12 + rcx], '{'
    jne .lit_c
    add r14, 2
    mov r8, r14                 ; expr start
    mov ecx, 1                  ; brace depth
.scan_e:
    cmp r14, r13
    jae .fin
    movzx eax, byte [r12 + r14]
    cmp al, '{'
    jne .se_rb
    inc ecx
    inc r14
    jmp .scan_e
.se_rb:
    cmp al, '}'
    jne .se_inc
    dec ecx
    jz .eval_sub
.se_inc:
    inc r14
    jmp .scan_e

.eval_sub:
    mov r9, r14
    sub r9, r8                  ; expr_len
    inc r14                     ; skip '}'
    ; Save lexer state
    mov rax, [rbx + VM_SRC]
    mov [rsp + 1024], rax
    mov rax, [rbx + VM_SRC_LEN]
    mov [rsp + 1032], rax
    mov rax, [rbx + VM_POS]
    mov [rsp + 1040], rax
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 1048], eax
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 1056], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 1064], rax
    mov rax, [rbx + VM_TOK_INT]
    mov [rsp + 1072], rax
    mov eax, [rbx + VM_CAN_REGEX]
    mov [rsp + 1080], eax

    lea rax, [r12 + r8]
    mov [rbx + VM_SRC], rax
    mov [rbx + VM_SRC_LEN], r9
    mov qword [rbx + VM_POS], 0
    mov dword [rbx + VM_CAN_REGEX], 1
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    lea rsi, [rsp + 1120]
    call js_parse_expr

    ; Restore lexer state
    mov rax, [rsp + 1024]
    mov [rbx + VM_SRC], rax
    mov rax, [rsp + 1032]
    mov [rbx + VM_SRC_LEN], rax
    mov rax, [rsp + 1040]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 1048]
    mov [rbx + VM_TOK_KIND], eax
    mov rax, [rsp + 1056]
    mov [rbx + VM_TOK_PTR], rax
    mov rax, [rsp + 1064]
    mov [rbx + VM_TOK_LEN], rax
    mov rax, [rsp + 1072]
    mov [rbx + VM_TOK_INT], rax
    mov eax, [rsp + 1080]
    mov [rbx + VM_CAN_REGEX], eax

    ; Stringify result and append to [rsp + r15]
    mov rdi, rbx
    lea rsi, [rsp + 1120]
    lea rdx, [rsp + 1144]
    lea rcx, [rsp + 1152]
    call val_to_str
    mov rdx, [rsp + 1152]
    mov rcx, 1020
    sub rcx, r15
    cmp rdx, rcx
    cmova rdx, rcx
    lea rdi, [rsp + r15]
    mov rsi, [rsp + 1144]
    push rdx
    call mem_copy
    pop rdx
    add r15, rdx
    jmp .loop

.lit_c:
    inc r14
    jmp .emit_c

.fin:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r15
    call vm_arena_strdup
    mov rcx, [rsp + 1168]
    mov dword [rcx + VAL_TYPE], JVT_STR
    mov [rcx + VAL_DATA], rax
    mov [rcx + VAL_LEN], r15
    add rsp, 1184
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; vm_eval_tagged_tmpl(rdi=vm, rsi=tag_fn_val, rdx=raw_ptr, rcx=raw_len, r8=out_val)
; Evaluates ES6 tagged template literal `tag`s0 ${e1} s1`` -> tag(strings, e1, ...)
; with frozen strings array & frozen strings.raw array!
vm_eval_tagged_tmpl:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..383]=args[16], [rsp+384..895]=cook_buf(512), [rsp+896..991]=saved lexer,
    ; [rsp+992..1015]=tmp_val, [rsp+1016]=out_val, [rsp+1024]=tag_fn_val,
    ; [rsp+1032]=strings_id, [rsp+1036]=raw_id, [rsp+1040]=argc, [rsp+1048]=seg_start
    sub rsp, 1072
    mov rbx, rdi
    mov [rsp + 1024], rsi
    mov r12, rdx                ; raw_ptr
    mov r13, rcx                ; raw_len
    mov [rsp + 1016], r8        ; out_val

    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .tt_done
    mov [rsp + 1032], eax       ; strings_id
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .tt_done
    mov [rsp + 1036], eax       ; raw_id
    ; Link strings.raw = raw_id and mark both frozen (HARR_FLAGS |= 4)
    mov ecx, [rsp + 1032]
    shl rcx, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov [r11 +  rcx + HARR_RAW_ID], eax
    pop r11
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    or dword [r11 +  rcx + HARR_FLAGS], 4
    pop r11
    mov edx, eax
    shl rdx, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    or dword [r11 +  rdx + HARR_FLAGS], 4
    pop r11

    ; args[0] = strings_arr
    mov dword [rsp + VAL_TYPE], JVT_ARR
    mov eax, [rsp + 1032]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov qword [rsp + 1040], 1   ; argc = 1

    xor r14, r14                ; raw_pos = 0
    mov qword [rsp + 1048], 0   ; seg_raw_start = 0
    xor r15, r15                ; cook_len = 0

.tt_loop:
    cmp r14, r13
    jae .tt_push_final
    movzx eax, byte [r12 + r14]
    cmp al, '\'
    jne .tt_chk_int
    inc r14
    cmp r14, r13
    jae .tt_push_final
    movzx eax, byte [r12 + r14]
    inc r14
    cmp al, 'n'
    jne .tt_t
    mov al, 10
    jmp .tt_emit
.tt_t:
    cmp al, 't'
    jne .tt_r
    mov al, 9
    jmp .tt_emit
.tt_r:
    cmp al, 'r'
    jne .tt_0
    mov al, 13
    jmp .tt_emit
.tt_0:
    cmp al, '0'
    jne .tt_emit
    xor al, al
.tt_emit:
    cmp r15, 508
    jae .tt_loop
    mov [rsp + 384 + r15], al
    inc r15
    jmp .tt_loop

.tt_chk_int:
    cmp al, '$'
    jne .tt_lit
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .tt_lit
    cmp byte [r12 + rcx], '{'
    jne .tt_lit

    ; Push current cooked & raw segment before ${...}
    push r14
    mov rdi, rbx
    lea rsi, [rsp + 8 + 384]
    mov rdx, r15
    call vm_arena_strdup
    mov dword [rsp + 8 + 992 + VAL_TYPE], JVT_STR
    mov [rsp + 8 + 992 + VAL_DATA], rax
    mov [rsp + 8 + 992 + VAL_LEN], r15
    mov rdi, rbx
    mov esi, [rsp + 8 + 1032]
    lea rdx, [rsp + 8 + 992]
    call vm_harr_push
    mov rdx, [rsp]              ; raw_pos at '$'
    sub rdx, [rsp + 8 + 1048]   ; seg_raw_len
    mov rsi, r12
    add rsi, [rsp + 8 + 1048]
    push rdx
    mov rdi, rbx
    call vm_arena_strdup
    pop rdx
    mov dword [rsp + 8 + 992 + VAL_TYPE], JVT_STR
    mov [rsp + 8 + 992 + VAL_DATA], rax
    mov [rsp + 8 + 992 + VAL_LEN], rdx
    mov rdi, rbx
    mov esi, [rsp + 8 + 1036]
    lea rdx, [rsp + 8 + 992]
    call vm_harr_push
    pop r14
    xor r15, r15

    ; Scan matching '}' for ${...}
    add r14, 2
    mov r8, r14
    mov ecx, 1
.tt_se:
    cmp r14, r13
    jae .tt_push_final
    movzx eax, byte [r12 + r14]
    cmp al, '{'
    jne .tt_serb
    inc ecx
    inc r14
    jmp .tt_se
.tt_serb:
    cmp al, '}'
    jne .tt_seinc
    dec ecx
    jz .tt_eval_e
.tt_seinc:
    inc r14
    jmp .tt_se

.tt_eval_e:
    mov r9, r14
    sub r9, r8                  ; expr_len
    inc r14                     ; skip '}'
    mov [rsp + 1048], r14       ; next seg_raw_start
    ; Save lexer state
    mov rax, [rbx + VM_SRC]
    mov [rsp + 896], rax
    mov rax, [rbx + VM_SRC_LEN]
    mov [rsp + 904], rax
    mov rax, [rbx + VM_POS]
    mov [rsp + 912], rax
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 920], eax
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 928], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 936], rax
    mov rax, [rbx + VM_TOK_INT]
    mov [rsp + 944], rax
    mov eax, [rbx + VM_CAN_REGEX]
    mov [rsp + 952], eax

    lea rax, [r12 + r8]
    mov [rbx + VM_SRC], rax
    mov [rbx + VM_SRC_LEN], r9
    mov qword [rbx + VM_POS], 0
    mov dword [rbx + VM_CAN_REGEX], 1
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    lea rsi, [rsp + 992]
    call js_parse_expr

    ; Restore lexer state
    mov rax, [rsp + 896]
    mov [rbx + VM_SRC], rax
    mov rax, [rsp + 904]
    mov [rbx + VM_SRC_LEN], rax
    mov rax, [rsp + 912]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 920]
    mov [rbx + VM_TOK_KIND], eax
    mov rax, [rsp + 928]
    mov [rbx + VM_TOK_PTR], rax
    mov rax, [rsp + 936]
    mov [rbx + VM_TOK_LEN], rax
    mov rax, [rsp + 944]
    mov [rbx + VM_TOK_INT], rax
    mov eax, [rsp + 952]
    mov [rbx + VM_CAN_REGEX], eax

    mov rax, [rsp + 1040]
    cmp rax, 16
    jae .tt_loop
    inc qword [rsp + 1040]
    imul rax, VAL_SIZE
    lea rdi, [rsp + rax]
    lea rsi, [rsp + 992]
    call val_copy
    jmp .tt_loop

.tt_lit:
    inc r14
    jmp .tt_emit

.tt_push_final:
    mov rdi, rbx
    lea rsi, [rsp + 384]
    mov rdx, r15
    call vm_arena_strdup
    mov dword [rsp + 992 + VAL_TYPE], JVT_STR
    mov [rsp + 992 + VAL_DATA], rax
    mov [rsp + 992 + VAL_LEN], r15
    mov rdi, rbx
    mov esi, [rsp + 1032]
    lea rdx, [rsp + 992]
    call vm_harr_push

    mov rdx, r13
    sub rdx, [rsp + 1048]
    jns .tt_rlen_ok
    xor edx, edx
.tt_rlen_ok:
    mov rsi, r12
    add rsi, [rsp + 1048]
    push rdx
    mov rdi, rbx
    call vm_arena_strdup
    pop rdx
    mov dword [rsp + 992 + VAL_TYPE], JVT_STR
    mov [rsp + 992 + VAL_DATA], rax
    mov [rsp + 992 + VAL_LEN], rdx
    mov rdi, rbx
    mov esi, [rsp + 1036]
    lea rdx, [rsp + 992]
    call vm_harr_push

    ; Invoke tag(strings, ...exprs)
    mov rdi, rbx
    mov rsi, [rsp + 1024]
    xor edx, edx
    mov rcx, rsp
    mov r8d, [rsp + 1040]
    mov r9, [rsp + 1016]
    call js_call_val
.tt_done:
    add rsp, 1072
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Expression Parser: Postfix (.prop, [idx], (args), ++, --)
; ============================================================================
js_parse_postfix:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, PF_FRAME
    mov rbx, rdi
    mov r12, rsi

    call js_parse_primary

.loop:
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_DOT
    je .do_dot
    cmp eax, TOK_QDOT
    je .do_qdot
    cmp eax, TOK_LBRACK
    je .do_bracket
    cmp eax, TOK_LPAREN
    je .do_call
    cmp eax, TOK_TMPL
    je .do_tagged_tmpl
    cmp eax, TOK_PLUSPLUS
    je .do_post_inc
    cmp eax, TOK_MINUSMINUS
    je .do_post_dec
    ; Support argumentless `new Ctor` (without `()`, e.g. `new Y`, `new MessageChannel`, `new Set`!)
    cmp dword [rbx + VM_IN_NEW], 0
    je .done
    mov dword [rbx + VM_IN_NEW], 0
    cmp dword [rbx + VM_SKIPPING], 0
    jne .done
    lea rdi, [rsp + PF_OBJ]
    mov rsi, r12
    call val_copy
    mov qword [rsp + PF_ARGC], 0
    mov dword [rsp + PF_IS_NEW], 1
    mov rdi, r12
    call val_set_null
    cmp dword [rsp + PF_OBJ + VAL_TYPE], JVT_FN
    je .new_noarg_fn
    cmp dword [rsp + PF_OBJ + VAL_TYPE], JVT_HOBJ
    je .new_noarg_cls
    cmp dword [rsp + PF_OBJ + VAL_TYPE], JVT_OBJ
    jne .done
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call es_exec_ctor
    test eax, eax
    jnz .done
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_p5_ctor
    jmp .done
.new_noarg_fn:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_instantiate_fn
    jmp .done
.new_noarg_cls:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_instantiate_class
    jmp .done

; --- Optional Chaining: a?.b, a?.[k], a?.(args) ---
.do_qdot:
    cmp dword [r12 + VAL_TYPE], JVT_NULL
    jne .qdot_nonnull
    ; Short-circuit to undefined and skip the chained operation!
    mov rdi, r12
    call val_set_null
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov rdi, rbx
    call js_lex_next            ; consume '?.'
    mov r15d, [rbx + VM_SKIPPING]
    mov dword [rbx + VM_SKIPPING], 1
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_LBRACK
    je .qd_skip_br
    cmp eax, TOK_LPAREN
    je .qd_skip_call
    ; Skip property ident/kw (and optional call parens if method call!)
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], TOK_LPAREN
    jne .qd_rest
.qd_skip_call:
    call .parse_arg_list
    jmp .qd_rest
.qd_skip_br:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    call js_parse_expr
    mov rdi, rbx
    mov esi, TOK_RBRACK
    call js_expect
.qd_rest:
    mov [rbx + VM_SKIPPING], r15d
    jmp .loop
.qdot_nonnull:
    ; Base is non-nullish: dispatch based on token after '?.'
    lea rdi, [rsp + PF_OBJ]
    mov rsi, r12
    call val_copy
    mov rdi, rbx
    call js_lex_next            ; consume '?.'
    cmp dword [rbx + VM_TOK_KIND], TOK_LBRACK
    je .do_bracket
    cmp dword [rbx + VM_TOK_KIND], TOK_LPAREN
    je .do_call
    jmp .dot_got_tok

; --- Postfix ++ / -- ---
.do_post_inc:
    mov r13d, 1
    jmp .post_incdec
.do_post_dec:
    mov r13d, -1
.post_incdec:
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    lea rdi, [rsp + PF_LV]
    lea rsi, [rbx + VM_LAST_LV]
    call val_copy
    mov rdi, r12
    call val_to_int
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    movsxd r13, r13d
    add rax, r13
    mov dword [rsp + PF_OBJ + VAL_TYPE], JVT_INT
    mov [rsp + PF_OBJ + VAL_DATA], rax
    mov rdi, rbx
    lea rsi, [rsp + PF_LV]
    lea rdx, [rsp + PF_OBJ]
    call js_lval_store
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    jmp .loop

; --- Bracket Indexing: base[expr] ---
.do_bracket:
    lea rdi, [rsp + PF_OBJ]
    mov rsi, r12
    call val_copy
    mov rdi, rbx
    call js_lex_next            ; consume '['
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    call js_parse_expr
    mov rdi, rbx
    mov esi, TOK_RBRACK
    call js_expect
    test eax, eax
    jz .done

    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov rdi, r12
    call val_set_null
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop

    mov eax, [rsp + PF_OBJ + VAL_TYPE]
    cmp eax, JVT_ARR
    je .br_arr
    cmp eax, JVT_HOBJ
    je .br_hobj
    cmp eax, JVT_BYTES
    je .br_bytes
    cmp eax, JVT_STR
    je .br_str
    cmp eax, JVT_NODE
    je .br_node
    cmp eax, JVT_FN
    je .br_fn
    cmp eax, JVT_OBJ
    je .br_obj
    jmp .loop

.br_node:
    ; Bracket access on DOM node: route through full .get_node_prop (handles textContent/innerHTML/className/style/classList/shadowRoot/id/value + es_dom_get_prop!)
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call val_to_str
    mov r13, [rsp + PF_P1]
    mov r14, [rsp + PF_L1]
    jmp .get_node_prop

.br_fn:
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call val_to_str
    mov rdi, rbx
    mov esi, [rsp + PF_OBJ + VAL_DATA]
    call vm_get_fn_obj
    test eax, eax
    js .loop
    mov r14d, eax
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_OBJ_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r14d
    mov rax, [rsp + PF_P1]
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], rax
    mov rax, [rsp + PF_L1]
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], rax
    mov rdi, rbx
    mov esi, r14d
    mov rdx, [rsp + PF_P1]
    mov rcx, [rsp + PF_L1]
    mov r8, r12
    call vm_hobj_get
    test eax, eax
    jnz .loop
    cmp r14d, [rbx + VM_WINDOW_OBJ]
    jne .loop
    mov rdi, rbx
    mov rsi, [rsp + PF_P1]
    mov rdx, [rsp + PF_L1]
    mov rcx, r12
    call vm_resolve_builtin
    jmp .loop

.br_obj:
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call val_to_str
    mov rax, [rsp + PF_OBJ + VAL_DATA]
    cmp rax, OBJ_STYLE
    je .br_style
    cmp rax, OBJ_DATASET
    je .br_dataset
    cmp rax, OBJ_DOCUMENT
    je .br_doc
    cmp rax, OBJ_MATH
    je .br_math
    cmp rax, OBJ_JSON
    je .br_json
    mov rdi, rbx
    mov esi, eax
    call vm_get_builtin_expando
    test eax, eax
    js .loop
    mov r14d, eax
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_OBJ_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r14d
    mov rax, [rsp + PF_P1]
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], rax
    mov rax, [rsp + PF_L1]
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], rax
    mov rdi, rbx
    lea rsi, [rsp + PF_OBJ]
    mov rdx, [rsp + PF_P1]
    mov rcx, [rsp + PF_L1]
    mov r8, r12
    call es_get_obj_prop
    test eax, eax
    jnz .loop
    mov rdi, rbx
    mov esi, r14d
    mov rdx, [rsp + PF_P1]
    mov rcx, [rsp + PF_L1]
    mov r8, r12
    call vm_hobj_get
    jmp .loop
.br_math:
    mov r14d, [rel g_math_hobj]
    jmp .br_ns_hobj
.br_json:
    mov r14d, [rel g_json_hobj]
.br_ns_hobj:
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_OBJ_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r14d
    mov rax, [rsp + PF_P1]
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], rax
    mov rax, [rsp + PF_L1]
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], rax
    mov rdi, rbx
    mov esi, r14d
    mov rdx, [rsp + PF_P1]
    mov rcx, [rsp + PF_L1]
    mov r8, r12
    call vm_hobj_get
    test eax, eax
    jnz .loop
    cmp r14d, [rbx + VM_WINDOW_OBJ]
    jne .loop
    mov rdi, rbx
    mov rsi, [rsp + PF_P1]
    mov rdx, [rsp + PF_L1]
    mov rcx, r12
    call vm_resolve_builtin
    jmp .loop
.br_style:
    mov r14d, [rsp + PF_OBJ + VAL_EXTRA]
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_STYLE_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r14d
    mov rax, [rsp + PF_P1]
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], rax
    mov rax, [rsp + PF_L1]
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], rax
    jmp .loop
.br_dataset:
    mov r14d, [rsp + PF_OBJ + VAL_EXTRA]
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_DATASET_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r14d
    mov rax, [rsp + PF_P1]
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], rax
    mov rax, [rsp + PF_L1]
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], rax
    mov rdi, rbx
    mov esi, r14d
    mov rdx, [rsp + PF_P1]
    mov rcx, [rsp + PF_L1]
    mov r8, r12
    call es_dataset_get
    jmp .loop
.br_doc:
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_DOC_EXPANDO
    mov rax, [rsp + PF_P1]
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], rax
    mov rax, [rsp + PF_L1]
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], rax
    mov rdi, rbx
    mov rsi, [rsp + PF_P1]
    mov rdx, [rsp + PF_L1]
    mov rcx, r12
    call es_doc_get_prop
    jmp .loop

.br_arr:
    ; Handle Symbol keys (e.g. arr[Symbol.iterator]) and non-numeric string keys on Array.prototype!
    mov eax, [rsp + PF_ARGS + VAL_TYPE]
    cmp eax, JVT_SYMBOL
    je .br_arr_prop
    cmp eax, JVT_STR
    jne .br_arr_idx
    cmp qword [rsp + PF_ARGS + VAL_LEN], 0
    je .br_arr_prop
    mov rcx, [rsp + PF_ARGS + VAL_DATA]
    movzx edx, byte [rcx]
    sub edx, '0'
    cmp edx, 9
    ja .br_arr_prop
.br_arr_idx:
    lea rdi, [rsp + PF_ARGS]
    call val_to_int
    mov r13, rax
    mov r14d, [rsp + PF_OBJ + VAL_DATA]
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_ARR_ELEM
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r14d
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r13
    mov rdi, rbx
    mov esi, r14d
    mov rdx, r13
    mov rcx, r12
    call vm_harr_get
    jmp .loop
.br_arr_prop:
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call val_to_str
    mov eax, [rsp + PF_OBJ + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .loop
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_ARR_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], eax
    mov rcx, [rsp + PF_P1]
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], rcx
    mov rcx, [rsp + PF_L1]
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], rcx
    ; Check own array expando first!
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov esi, [r11 +  rax + HARR_EXP_OBJ]
    pop r11
    test esi, esi
    js .br_arr_chklen
    mov rdi, rbx
    mov rdx, [rsp + PF_P1]
    mov rcx, [rsp + PF_L1]
    mov r8, r12
    call vm_hobj_get_raw
    test eax, eax
    jnz .loop
.br_arr_chklen:
    mov rdi, [rsp + PF_P1]
    mov rsi, [rsp + PF_L1]
    lea rdx, [rel s_length]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .br_arr_proto
    mov eax, [rsp + PF_OBJ + VAL_DATA]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov eax, [r11 +  rax + HARR_LEN]
    pop r11
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop
.br_arr_proto:
    mov rdi, rbx
    mov esi, [rbx + VM_PROTO_ARR]
    mov rdx, [rsp + PF_P1]
    mov rcx, [rsp + PF_L1]
    mov r8, r12
    call vm_hobj_get
    jmp .loop

.br_hobj:
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call val_to_str
    mov r14d, [rsp + PF_OBJ + VAL_DATA]
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_OBJ_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r14d
    mov rax, [rsp + PF_P1]
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], rax
    mov rax, [rsp + PF_L1]
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], rax
    mov rdi, rbx
    mov esi, r14d
    mov rdx, [rsp + PF_P1]
    mov rcx, [rsp + PF_L1]
    mov r8, r12
    call vm_hobj_get
    test eax, eax
    jnz .loop
    cmp r14d, [rbx + VM_WINDOW_OBJ]
    jne .loop
    mov rdi, rbx
    mov rsi, [rsp + PF_P1]
    mov rdx, [rsp + PF_L1]
    mov rcx, r12
    call vm_resolve_builtin
    jmp .loop

.br_bytes:
    mov eax, [rsp + PF_ARGS + VAL_TYPE]
    cmp eax, JVT_SYMBOL
    je .br_undef
    lea rdi, [rsp + PF_ARGS]
    call val_to_int
    mov r13, rax                ; elem index
    mov r14, [rsp + PF_OBJ + VAL_DATA]
    mov r15, [rsp + PF_OBJ + VAL_LEN] ; byteLength
    mov ecx, [rsp + PF_OBJ + VAL_EXTRA]
    cmp ecx, 1
    je .br_i32arr
    cmp ecx, 2
    je .br_f64arr
    cmp ecx, 3
    je .br_f32arr
    ; Uint8Array (1 byte/elem)
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_BYTES_ELEM
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r15d
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r14
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r13
    cmp r13, r15
    jae .br_b0
    movzx eax, byte [r14 + r13]
    jmp .br_bret
.br_i32arr:
    shr r15, 2                  ; elem count
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_INT32_ELEM
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r15d
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r14
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r13
    cmp r13, r15
    jae .br_b0
    movsxd rax, dword [r14 + r13 * 4]
    jmp .br_bret
.br_f64arr:
    shr r15, 3                  ; elem count
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_F64_ELEM
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r15d
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r14
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r13
    cmp r13, r15
    jae .br_b0
    mov rax, [r14 + r13 * 8]
    mov dword [r12 + VAL_TYPE], JVT_FLOAT
    mov [r12 + VAL_DATA], rax
    jmp .loop
.br_f32arr:
    shr r15, 2                  ; elem count
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_F32_ELEM
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r15d
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r14
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r13
    cmp r13, r15
    jae .br_b0
    movss xmm0, [r14 + r13 * 4]
    cvtss2sd xmm0, xmm0
    mov dword [r12 + VAL_TYPE], JVT_FLOAT
    movsd [r12 + VAL_DATA], xmm0
    jmp .loop
.br_b0:
    xor eax, eax
.br_bret:
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop

.br_str:
    mov eax, [rsp + PF_ARGS + VAL_TYPE]
    cmp eax, JVT_INT
    je .br_str_int
    cmp eax, JVT_FLOAT
    je .br_str_flt
    cmp eax, JVT_STR
    jne .br_str_prop
    ; Check if string key is a pure non-negative ASCII integer (e.g. "0", "12")
    mov rcx, [rsp + PF_ARGS + VAL_LEN]
    test rcx, rcx
    jz .br_str_prop
    mov rsi, [rsp + PF_ARGS + VAL_DATA]
    xor eax, eax
.br_str_chkdig:
    movzx edx, byte [rsi]
    sub edx, '0'
    cmp edx, 9
    ja .br_str_prop
    imul rax, rax, 10
    add rax, rdx
    inc rsi
    dec rcx
    jnz .br_str_chkdig
    jmp .br_str_idx
.br_str_flt:
    lea rdi, [rsp + PF_ARGS]
    call val_to_int
    jmp .br_str_idx
.br_str_int:
    mov rax, [rsp + PF_ARGS + VAL_DATA]
.br_str_idx:
    cmp rax, [rsp + PF_OBJ + VAL_LEN]
    jae .br_undef
    mov rsi, [rsp + PF_OBJ + VAL_DATA]
    add rsi, rax
    mov edx, 1
    mov rdi, rbx
    call vm_arena_strdup
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov [r12 + VAL_DATA], rax
    mov qword [r12 + VAL_LEN], 1
    jmp .loop
.br_str_prop:
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call val_to_str
    mov r13, [rsp + PF_P1]
    mov r14, [rsp + PF_L1]
    jmp .get_str_prop
.br_undef:
    jmp .loop

; --- Member Access: obj.prop or obj.method(...) ---
.do_dot:
    lea rdi, [rsp + PF_OBJ]
    mov rsi, r12
    call val_copy
    mov rdi, rbx
    call js_lex_next
.dot_got_tok:
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_IDENT
    je .got_prop
    cmp eax, KW_LET
    jb .bad_dot
    cmp eax, KW_AWAIT
    jbe .got_prop
    cmp eax, KW_DO
    jb .bad_dot
    cmp eax, KW_VOID
    jbe .got_prop
.bad_dot:
    mov rdi, rbx
    lea rsi, [rel err_unexpected]
    call vm_set_error
    jmp .done

.got_prop:
    mov r13, [rbx + VM_TOK_PTR]
    mov r14, [rbx + VM_TOK_LEN]
    mov [rsp + PF_MPTR], r13
    mov [rsp + PF_MLEN], r14
    mov rdi, rbx
    call js_lex_next

    cmp dword [rbx + VM_IN_NEW], 0
    jne .dot_prop_get           ; `new obj.Ctor(...)` must evaluate property then construct in .do_call!
    cmp dword [rbx + VM_TOK_KIND], TOK_LPAREN
    je .do_method_call

.dot_prop_get:
    ; Property GET
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov rdi, r12
    call val_set_null

    mov eax, [rsp + PF_OBJ + VAL_TYPE]
    cmp eax, JVT_OBJ
    je .get_obj_prop
    cmp eax, JVT_NODE
    je .get_node_prop
    cmp eax, JVT_STR
    je .get_str_prop
    cmp eax, JVT_HOBJ
    je .get_hobj_prop
    cmp eax, JVT_ARR
    je .get_arr_prop
    cmp eax, JVT_FN
    je .get_fn_prop
    cmp eax, JVT_NATIVE_FN
    je .get_nfn_prop
    cmp eax, JVT_SYMBOL
    je .get_sym_prop
    cmp eax, JVT_BYTES
    je .get_bytes_prop
    cmp eax, JVT_CTX2D
    je .get_ctx2d_prop
    cmp eax, JVT_WASM
    je .get_wasm_prop
    cmp eax, JVT_WS
    je .get_ws_prop
    cmp eax, JVT_WEBGL
    je .get_webgl_prop
    cmp eax, JVT_AUDIOCTX
    je .get_audioctx_prop
    jmp .loop

.get_fn_prop:
    mov r15d, [rsp + PF_OBJ + VAL_DATA]
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_FN_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r15d
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r13
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r14
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    ; Check .length / .name on JVT_FN first
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_length]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .gfp_obj
    imul rax, r15, FN_SIZE
    mov eax, [rbx + VM_FUNCS_OFF + rax + FN_PARAM_COUNT]
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop
.gfp_obj:
    mov rdi, rbx
    mov esi, r15d
    call vm_get_fn_obj
    test eax, eax
    js .get_nfn_prop
    mov rdi, rbx
    mov esi, eax
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call vm_hobj_get
    test eax, eax
    jnz .loop
.get_nfn_prop:
    ; Check .length on JVT_NATIVE_FN before Function.prototype
    cmp dword [rsp + PF_OBJ + VAL_TYPE], JVT_NATIVE_FN
    jne .gnp_proto
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_length]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .gnp_proto
    mov edi, [rsp + PF_OBJ + VAL_DATA]
    call es_nfn_length
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop
.gnp_proto:
    ; Look up Function.prototype (call/apply/bind/toString)
    mov rdi, rbx
    mov esi, [rbx + VM_PROTO_FN]
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call vm_hobj_get
    jmp .loop

.get_sym_prop:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_description_vm]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .loop
    mov rdi, rbx
    mov esi, [rsp + PF_OBJ + VAL_DATA]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call es_symbol_desc
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov rax, [rsp + PF_P1]
    mov [r12 + VAL_DATA], rax
    mov rax, [rsp + PF_L1]
    mov [r12 + VAL_LEN], rax
    jmp .loop

.get_ws_prop:
    mov rdi, rbx
    mov esi, [rsp + PF_OBJ + VAL_DATA]
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call vm_ws_get_prop
    jmp .loop

.get_webgl_prop:
    mov rdi, r13
    mov rsi, r14
    mov rdx, r12
    call vm_webgl_get_prop
    jmp .loop

.get_audioctx_prop:
    mov rdi, [rsp + PF_OBJ + VAL_DATA]
    mov rsi, r13
    mov rdx, r14
    mov rcx, r12
    call vm_audioctx_get_prop
    jmp .loop

.get_hobj_prop:
    mov r15d, [rsp + PF_OBJ + VAL_DATA]
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_OBJ_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r15d
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r13
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r14
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    ; Special dynamic properties: Map/Set .size and ArrayBuffer .byteLength
    cmp r15d, VM_MAX_OBJS
    jae .loop
    imul rax, r15, HOBJ_SIZE
    lea r8, [rbx + VM_OBJS_OFF + rax]
    test dword [r8 + HOBJ_FLAGS], OBJF_MAP | OBJF_SET
    jz .ghp_ab
    push r8
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_size]
    mov ecx, 4
    call str_eq
    pop r8
    test eax, eax
    jz .ghp_ab
    mov eax, [r8 + HOBJ_EXTRA]  ; keys/items arr_id
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov eax, [r11 +  rax + HARR_LEN]
    pop r11
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop
.ghp_ab:
    test dword [r8 + HOBJ_FLAGS], OBJF_ARRAYBUF
    jz .ghp_norm
    push r8
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_byteLength]
    mov ecx, 10
    call str_eq
    pop r8
    test eax, eax
    jz .ghp_norm
    mov rax, [r8 + HOBJ_EXTRA2]
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop
.ghp_norm:
    mov rdi, rbx
    mov esi, r15d
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call vm_hobj_get
    ; Restore VM_LAST_LV AFTER vm_hobj_get in case getter / Proxy trap clobbered it!
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_OBJ_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r15d
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r13
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r14
    test eax, eax
    jnz .loop
    ; If this is the global window HOBJ, also resolve built-in globals (window.document, window.MessageChannel, etc.)!
    cmp r15d, [rbx + VM_WINDOW_OBJ]
    jne .loop
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r14
    mov rcx, r12
    call vm_resolve_builtin
    jmp .loop

.get_arr_prop:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_length]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .gap_raw
    mov eax, [rsp + PF_OBJ + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .loop
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_ARR_LEN
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], eax
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov eax, [r11 +  rax + HARR_LEN]
    pop r11
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop
.gap_raw:
    mov eax, [rsp + PF_OBJ + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .gap_proto
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_ARR_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], eax
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r13
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r14
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov esi, [r11 +  rax + HARR_EXP_OBJ]
    pop r11
    test esi, esi
    js .gap_chk_raw
    mov rdi, rbx
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call vm_hobj_get_raw
    test eax, eax
    jnz .loop
.gap_chk_raw:
    cmp r14, 3
    jne .gap_proto
    cmp word [r13], 'ra'
    jne .gap_proto
    cmp byte [r13 + 2], 'w'
    jne .gap_proto
    mov eax, [rsp + PF_OBJ + VAL_DATA]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov eax, [r11 +  rax + HARR_RAW_ID]
    pop r11
    test eax, eax
    js .gap_proto
    mov dword [r12 + VAL_TYPE], JVT_ARR
    mov [r12 + VAL_DATA], rax
    mov qword [r12 + VAL_LEN], 0
    jmp .loop
.gap_proto:
    ; Look up Array.prototype (CRITICAL: `[].slice` in Preact!)
    mov rdi, rbx
    mov esi, [rbx + VM_PROTO_ARR]
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call vm_hobj_get
    jmp .loop

.get_bytes_prop:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_byteLength]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .gbp_len
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov rax, [rsp + PF_OBJ + VAL_LEN]
    mov [r12 + VAL_DATA], rax
    jmp .loop
.gbp_len:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_length]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .loop
    mov rax, [rsp + PF_OBJ + VAL_LEN]
    mov ecx, [rsp + PF_OBJ + VAL_EXTRA]
    cmp ecx, 1
    je .gbp_sh2
    cmp ecx, 3
    je .gbp_sh2
    cmp ecx, 2
    jne .gbp_st
    shr rax, 3
    jmp .gbp_st
.gbp_sh2:
    shr rax, 2
.gbp_st:
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop

.get_str_prop:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_length]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .gsp_proto
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov rax, [rsp + PF_OBJ + VAL_LEN]
    mov [r12 + VAL_DATA], rax
    jmp .loop
.gsp_proto:
    mov rdi, rbx
    mov esi, [rbx + VM_PROTO_STR]
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call vm_hobj_get
    jmp .loop

.get_ctx2d_prop:
    mov r15d, [rsp + PF_OBJ + VAL_DATA]
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_CTX2D_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r15d
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r13
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r14
    jmp .loop

.get_wasm_prop:
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_memory]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .loop
    mov rdi, [rsp + PF_OBJ + VAL_DATA]
    test rdi, rdi
    jz .loop
    lea rsi, [rsp + PF_L1]
    call wasm_get_memory
    test rax, rax
    jz .loop
    mov dword [r12 + VAL_TYPE], JVT_BYTES
    mov [r12 + VAL_DATA], rax
    mov rax, [rsp + PF_L1]
    mov [r12 + VAL_LEN], rax
    jmp .loop

.get_obj_prop:
    mov rax, [rsp + PF_OBJ + VAL_DATA]
    cmp rax, OBJ_DOCUMENT
    je .get_doc_prop
    cmp rax, OBJ_STYLE
    je .get_style_prop
    cmp rax, OBJ_DATASET
    je .get_dataset_prop
    cmp rax, OBJ_MATH
    je .get_math_prop
    cmp rax, OBJ_JSON
    je .get_json_prop
    cmp rax, OBJ_LOCALSTORAGE
    je .get_ls_prop
    jmp .get_obj_es
.get_json_prop:
    mov r15d, [rel g_json_hobj]
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_OBJ_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r15d
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r13
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r14
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    mov rdi, rbx
    lea rsi, [rsp + PF_OBJ]
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call es_get_obj_prop
    test eax, eax
    jnz .loop
    mov rdi, rbx
    mov esi, r15d
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call vm_hobj_get
    jmp .loop
.get_dataset_prop:
    mov r15d, [rsp + PF_OBJ + VAL_EXTRA]
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_DATASET_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r15d
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r13
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r14
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    mov rdi, rbx
    mov esi, r15d
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call es_dataset_get
    jmp .loop
.get_obj_es:
    mov rdi, rbx
    mov esi, [rsp + PF_OBJ + VAL_DATA]
    call vm_get_builtin_expando
    mov r15d, eax
    test r15d, r15d
    js .goe_skip
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_OBJ_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r15d
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r13
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r14
.goe_skip:
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    mov rdi, rbx
    lea rsi, [rsp + PF_OBJ]
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call es_get_obj_prop
    test eax, eax
    jnz .loop
    test r15d, r15d
    js .loop
    mov rdi, rbx
    mov esi, r15d
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call vm_hobj_get
    jmp .loop

.get_ls_prop:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_length]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .loop
    call vm_ls_get_length
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop

.get_math_prop:
    mov r15d, [rel g_math_hobj]
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_OBJ_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r15d
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r13
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r14
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_PI]
    mov ecx, 2
    call str_eq
    test eax, eax
    jnz .gmp_pi
    mov rdi, rbx
    lea rsi, [rsp + PF_OBJ]
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call es_get_obj_prop
    test eax, eax
    jnz .loop
    mov rdi, rbx
    mov esi, r15d
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call vm_hobj_get
    jmp .loop
.gmp_pi:
    mov dword [r12 + VAL_TYPE], JVT_FLOAT
    mov rax, [rel f64_pi]
    mov [r12 + VAL_DATA], rax
    jmp .loop

.get_doc_prop:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_title]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .gd_body
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_DOC_TITLE
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    mov r15, [rbx + VM_DOC]
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov rax, [r15 + DOC_TITLE_PTR]
    test rax, rax
    jnz .dt_ok
    lea rax, [rel s_sp]
.dt_ok:
    mov [r12 + VAL_DATA], rax
    mov eax, [r15 + DOC_TITLE_LEN]
    mov [r12 + VAL_LEN], rax
    jmp .loop
.gd_body:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_body]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .gd_cookie
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    mov r15, [rbx + VM_DOC]
    mov eax, [r15 + DOC_BODY_NODE]
    test eax, eax
    js .loop
    mov dword [r12 + VAL_TYPE], JVT_NODE
    mov [r12 + VAL_DATA], rax
    jmp .loop
.gd_cookie:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_cookie]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .gd_es_prop
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_DOC_COOKIE
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    mov rdi, rbx
    lea rsi, [rsp + PF_P1]
    lea rdx, [rsp + PF_L1]
    call vm_get_cookie_host
    mov rdi, [rsp + PF_P1]
    mov rsi, [rsp + PF_L1]
    xor edx, edx
    xor ecx, ecx
    mov rax, [rbx + VM_DOC]
    test rax, rax
    jz .gd_ck_call
    mov rax, [rax + DOC_BASE_URL_PTR]
    test rax, rax
    jz .gd_ck_call
    lea rdx, [rax + URL_PATH]
    mov ecx, [rax + URL_PATH_LEN]
.gd_ck_call:
    lea r8, [rsp + PF_SCRATCH]
    mov r9d, 1023
    call http_cookie_get_path
    test rax, rax
    js .gd_ck_empty
    mov r15, rax
    mov rdi, rbx
    lea rsi, [rsp + PF_SCRATCH]
    mov rdx, r15
    call vm_arena_strdup
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov [r12 + VAL_DATA], rax
    mov [r12 + VAL_LEN], r15
    jmp .loop
.gd_ck_empty:
    mov dword [r12 + VAL_TYPE], JVT_STR
    lea rax, [rel s_sp]
    mov [r12 + VAL_DATA], rax
    mov qword [r12 + VAL_LEN], 0
    jmp .loop
.gd_es_prop:
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_DOC_EXPANDO
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r13
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r14
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r14
    mov rcx, r12
    call es_doc_get_prop
    jmp .loop

.get_style_prop:
    mov r15d, [rsp + PF_OBJ + VAL_EXTRA]
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_STYLE_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r15d
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r13
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r14
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop

    mov r8, [rbx + VM_DOC]
    mov rax, [r8 + DOC_NODES_PTR]
    movsxd rcx, r15d
    shl rcx, 7
    lea r8, [rax + rcx]

    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_js_display]
    mov ecx, 7
    push r8
    call str_eq
    pop r8
    test eax, eax
    jz .gs_color
    movzx eax, byte [r8 + NODE_STYLE_DISPLAY]
    cmp eax, DISPLAY_NONE
    je .gd_none
    cmp eax, DISPLAY_BLOCK
    je .gd_blk
    cmp eax, DISPLAY_INLINE
    je .gd_inl
    cmp eax, DISPLAY_FLEX
    je .gd_flex
    lea rax, [rel s_disp_ib]
    mov ecx, 12
    jmp .gd_set
.gd_flex:
    lea rax, [rel s_disp_flex]
    mov ecx, 4
    jmp .gd_set
.gd_none:
    lea rax, [rel s_disp_none]
    mov ecx, 4
    jmp .gd_set
.gd_blk:
    lea rax, [rel s_disp_block]
    mov ecx, 5
    jmp .gd_set
.gd_inl:
    lea rax, [rel s_disp_inline]
    mov ecx, 6
.gd_set:
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov [r12 + VAL_DATA], rax
    mov [r12 + VAL_LEN], rcx
    jmp .loop

.gs_color:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_js_color]
    mov ecx, 5
    push r8
    call str_eq
    pop r8
    test eax, eax
    jz .gs_bg
    mov edi, [r8 + NODE_STYLE_FG]
    and edi, 0xFFFFFF
    jmp .fmt_hex_col
.gs_bg:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_js_bgColor]
    mov ecx, 15
    push r8
    call str_eq
    pop r8
    test eax, eax
    jz .loop
    mov edi, [r8 + NODE_STYLE_BG]
    and edi, 0xFFFFFF
.fmt_hex_col:
    mov byte [rsp + PF_SCRATCH], '#'
    lea rsi, [rsp + PF_SCRATCH + 1]
    mov edx, 6
    call u64_to_hex
    mov rdi, rbx
    lea rsi, [rsp + PF_SCRATCH]
    mov edx, 7
    call vm_arena_strdup
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov [r12 + VAL_DATA], rax
    mov qword [r12 + VAL_LEN], 7
    jmp .loop

.get_node_prop:
    mov r15d, [rsp + PF_OBJ + VAL_DATA]
    ; el.style
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_style]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .gn_cl
    mov dword [r12 + VAL_TYPE], JVT_OBJ
    mov [r12 + VAL_EXTRA], r15d
    mov qword [r12 + VAL_DATA], OBJ_STYLE
    jmp .loop
.gn_cl:
    ; el.classList
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_classList]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .gn_sr
    mov dword [r12 + VAL_TYPE], JVT_OBJ
    mov [r12 + VAL_EXTRA], r15d
    mov qword [r12 + VAL_DATA], OBJ_CLASSLIST
    jmp .loop
.gn_sr:
    ; el.shadowRoot
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_shadowRoot]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .gn_lval
    mov rdi, rbx
    mov esi, r15d
    call vm_get_shadow_root
    test eax, eax
    js .loop
    mov dword [r12 + VAL_TYPE], JVT_NODE
    mov [r12 + VAL_DATA], rax
    jmp .loop

.gn_lval:
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NODE_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r15d
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r13
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r14
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop

    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_textContent]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .gn_inner
    ; Check expando/prototype override (e.g. ShadowRoot.prototype.textContent) first!
    mov rdi, rbx
    mov esi, r15d
    call vm_peek_node_expando
    test eax, eax
    js .gn_tc_native
    mov rdi, rbx
    mov esi, eax
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call vm_hobj_get
    test eax, eax
    jnz .loop
.gn_tc_native:
    mov rdi, [rbx + VM_DOC]
    mov esi, r15d
    lea rdx, [rsp + PF_SCRATCH]
    mov ecx, 1024
    call dom_get_text_content
    push rax
    mov rdi, rbx
    lea rsi, [rsp + PF_SCRATCH + 8]
    mov rdx, rax
    call vm_arena_strdup
    pop rcx
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov [r12 + VAL_DATA], rax
    mov [r12 + VAL_LEN], rcx
    jmp .loop

.gn_inner:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_innerHTML]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .gn_value
    mov rdi, rbx
    mov esi, r15d
    call vm_peek_node_expando
    test eax, eax
    js .gn_ih_native
    mov rdi, rbx
    mov esi, eax
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call vm_hobj_get
    test eax, eax
    jnz .loop
.gn_ih_native:
    mov esi, r15d
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r15d
    shl rax, 7
    cmp dword [r9 + rax + NODE_TAG_ID], TAG_TEMPLATE
    jne .gn_inner_go
    mov rdi, rbx
    call es_template_get_frag
    test eax, eax
    js .gn_inner_go
    mov esi, eax
.gn_inner_go:
    mov rdi, [rbx + VM_DOC]
    lea rdx, [rsp + PF_SCRATCH]
    mov ecx, 1024
    call dom_get_outer_html
    push rax
    mov rdi, rbx
    lea rsi, [rsp + PF_SCRATCH + 8]
    mov rdx, rax
    call vm_arena_strdup
    pop rcx
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov [r12 + VAL_DATA], rax
    mov [r12 + VAL_LEN], rcx
    jmp .loop

.gn_value:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_value]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .gn_id
    mov r8, [rbx + VM_DOC]
    mov rax, [r8 + DOC_NODES_PTR]
    movsxd rcx, r15d
    shl rcx, 7
    mov rdx, [rax + rcx + NODE_INPUT_BUF]
    test rdx, rdx
    jz .gn_val_attr
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov [r12 + VAL_DATA], rdx
    mov eax, [rax + rcx + NODE_INPUT_LEN]
    mov [r12 + VAL_LEN], rax
    jmp .loop
.gn_val_attr:
    mov rdi, [rbx + VM_DOC]
    mov esi, r15d
    lea rdx, [rel s_value]
    mov ecx, 5
    lea r8, [rsp + PF_P1]
    lea r9, [rsp + PF_L1]
    call dom_get_attr
    test eax, eax
    jz .loop
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov rax, [rsp + PF_P1]
    mov [r12 + VAL_DATA], rax
    mov rax, [rsp + PF_L1]
    mov [r12 + VAL_LEN], rax
    jmp .loop

.gn_id:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_id]
    mov ecx, 2
    call str_eq
    test eax, eax
    jz .gn_cls
    mov rdi, [rbx + VM_DOC]
    mov esi, r15d
    lea rdx, [rel s_id]
    mov ecx, 2
    lea r8, [rsp + PF_P1]
    lea r9, [rsp + PF_L1]
    call dom_get_attr
    test eax, eax
    jz .loop
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov rax, [rsp + PF_P1]
    mov [r12 + VAL_DATA], rax
    mov rax, [rsp + PF_L1]
    mov [r12 + VAL_LEN], rax
    jmp .loop

.gn_cls:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_className]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .gn_wh
    mov rdi, [rbx + VM_DOC]
    mov esi, r15d
    lea rdx, [rel s_class]
    mov ecx, 5
    lea r8, [rsp + PF_P1]
    lea r9, [rsp + PF_L1]
    call dom_get_attr
    test eax, eax
    jz .loop
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov rax, [rsp + PF_P1]
    mov [r12 + VAL_DATA], rax
    mov rax, [rsp + PF_L1]
    mov [r12 + VAL_LEN], rax
    jmp .loop

.gn_wh:
    ; canvasEl.width / canvasEl.height
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_width]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .gn_h
    mov r8d, 300
    jmp .gn_ai_chk
.gn_h:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_height]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .gn_es_dom
    mov r8d, 150
.gn_ai_chk:
    push r8
    mov rdi, [rbx + VM_DOC]
    mov esi, r15d
    mov rdx, r13
    mov rcx, r14
    lea r8, [rsp + 8 + PF_P1]
    lea r9, [rsp + 8 + PF_L1]
    call dom_get_attr
    pop r8
    test eax, eax
    jz .gn_ai_def
    mov rdi, [rsp + PF_P1]
    mov rsi, [rsp + PF_L1]
    lea rdx, [rsp + PF_P2]
    call dec_to_i64
    test rax, rax
    jz .gn_ai_def
    mov r8, [rsp + PF_P2]
.gn_ai_def:
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], r8
    jmp .loop
.gn_es_dom:
    mov rdi, rbx
    mov esi, r15d
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call es_dom_get_prop
    jmp .loop

; --- Method Call: obj.method(args...) ---
.do_method_call:
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov rdi, r12
    call val_set_null
    call .parse_arg_list
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop

    mov r13, [rsp + PF_MPTR]
    mov r14, [rsp + PF_MLEN]
    mov eax, [rsp + PF_OBJ + VAL_TYPE]
    cmp eax, JVT_OBJ
    je .mc_obj
    cmp eax, JVT_NODE
    je .mc_node
    cmp eax, JVT_STR
    je .mc_str
    cmp eax, JVT_ARR
    je .mc_arr
    cmp eax, JVT_FN
    je .mc_fn
    cmp eax, JVT_NATIVE_FN
    je .mc_fn
    cmp eax, JVT_INT
    je .mc_num
    cmp eax, JVT_FLOAT
    je .mc_num
    cmp eax, JVT_BIGINT
    je .mc_num
    cmp eax, JVT_BYTES
    je .mc_bytes
    cmp eax, JVT_CTX2D
    je .mc_ctx2d
    cmp eax, JVT_WASM
    je .mc_wasm
    cmp eax, JVT_HOBJ
    je .mc_hobj
    cmp eax, JVT_WS
    je .mc_ws
    cmp eax, JVT_WEBGL
    je .mc_webgl
    cmp eax, JVT_AUDIOCTX
    je .mc_audioctx
    jmp .loop

.mc_fn:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call es_exec_fn_method
    jmp .loop

.mc_num:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call es_exec_num_method
    jmp .loop

.mc_ws:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_ws
    jmp .loop

.mc_webgl:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_webgl
    jmp .loop

.mc_audioctx:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_audioctx
    jmp .loop

.mc_str:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_str
    jmp .loop

.mc_arr:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_arr
    jmp .loop

.mc_ctx2d:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_ctx2d
    jmp .loop

.mc_wasm:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_wasm
    jmp .loop

.mc_hobj:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_hobj_method
    jmp .loop

.mc_bytes:
    ; bytes.subarray(start, end)
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_subarray]
    mov ecx, 8
    call str_eq
    test eax, eax
    jnz .bs_sub
    ; Allow .then(fn) directly on JVT_BYTES (e.g. resp.arrayBuffer().then(buf => ...))!
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_then]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .loop
    sub rsp, 32
    mov rdi, rbx
    lea rsi, [rsp + 32 + PF_OBJ]
    mov rdx, rsp
    call vm_promise_wrap
    mov esi, [rsp + VAL_DATA]
    add rsp, 32
    mov rdi, rbx
    mov rdx, rsp
    mov rcx, r12
    xor r8d, r8d
    call vm_promise_then_catch
    jmp .loop
.bs_sub:
    mov r8, [rsp + PF_OBJ + VAL_LEN]
    xor r9, r9
    mov r10, r8
    cmp qword [rsp + PF_ARGC], 1
    jb .bs_ok
    push r8
    push r10
    lea rdi, [rsp + 16 + PF_ARGS]
    call val_to_int
    pop r10
    pop r8
    mov r9, rax
    test r9, r9
    jns .bs_a
    xor r9, r9
.bs_a:
    cmp r9, r8
    cmova r9, r8
    cmp qword [rsp + PF_ARGC], 2
    jb .bs_ok
    push r8
    push r9
    lea rdi, [rsp + 16 + PF_ARGS + VAL_SIZE]
    call val_to_int
    pop r9
    pop r8
    mov r10, rax
    test r10, r10
    jns .bs_b
    xor r10, r10
.bs_b:
    cmp r10, r8
    cmova r10, r8
.bs_ok:
    sub r10, r9
    jns .bs_l
    xor r10, r10
.bs_l:
    mov dword [r12 + VAL_TYPE], JVT_BYTES
    mov rax, [rsp + PF_OBJ + VAL_DATA]
    add rax, r9
    mov [r12 + VAL_DATA], rax
    mov [r12 + VAL_LEN], r10
    jmp .loop

.mc_obj:
    mov rax, [rsp + PF_OBJ + VAL_DATA]
    cmp rax, OBJ_CONSOLE
    je .mc_console
    cmp rax, OBJ_DOCUMENT
    je .mc_document
    cmp rax, OBJ_WINDOW
    je .mc_window
    cmp rax, OBJ_STYLE
    je .mc_style
    cmp rax, OBJ_MATH
    je .mc_math
    cmp rax, OBJ_JSON
    je .mc_json
    cmp rax, OBJ_WASM_NS
    je .mc_wasm_ns
    cmp rax, OBJ_CLASSLIST
    je .mc_classlist
    cmp rax, OBJ_LOCALSTORAGE
    je .mc_localstorage
    cmp rax, OBJ_PROMISE_CTOR
    je .mc_promise_ns
    cmp rax, OBJ_OBJECT_NS
    je .mc_object_ns
    cmp rax, OBJ_ARRAY_NS
    je .mc_array_ns
    ; Phase 6 ES2022+ namespaces (Symbol, Reflect, String, Number, Date, performance, history, sessionStorage, SW, caches, indexedDB)
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call es_exec_ns_method
    test eax, eax
    jnz .loop
    ; Check expando methods attached to built-in JVT_OBJ namespaces (e.g. Reflect.defineMetadata)
    mov rax, [rsp + PF_OBJ + VAL_DATA]
    cmp rax, 128
    jae .loop
    lea rcx, [rel g_builtin_obj_expando]
    mov esi, [rcx + rax * 4]
    test esi, esi
    js .loop
    mov [rsp + PF_OBJ + VAL_DATA], rsi
    mov dword [rsp + PF_OBJ + VAL_TYPE], JVT_HOBJ
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_hobj_method
    jmp .loop

.mc_style:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call es_style_method
    jmp .loop

.mc_promise_ns:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call es_exec_ns_method
    test eax, eax
    jnz .loop
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_promise_ns
    jmp .loop

.mc_object_ns:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call es_exec_ns_method
    test eax, eax
    jnz .loop
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_object_ns
    jmp .loop

.mc_array_ns:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call es_exec_ns_method
    test eax, eax
    jnz .loop
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_array_ns
    jmp .loop

.mc_localstorage:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_localstorage
    jmp .loop

.mc_math:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call es_exec_ns_method
    test eax, eax
    jnz .loop
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_math
    jmp .loop

.mc_classlist:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_classlist
    jmp .loop

.mc_json:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_parse]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .mc_jstr
    cmp qword [rsp + PF_ARGC], 1
    jb .loop
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call val_to_str
    mov rdi, rbx
    mov rsi, [rsp + PF_P1]
    mov rdx, [rsp + PF_L1]
    mov rcx, r12
    call json_parse_str
    jmp .loop
.mc_jstr:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_stringify]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .loop
    cmp qword [rsp + PF_ARGC], 1
    jb .loop
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    mov rdx, r12
    call json_stringify_val
    jmp .loop

.mc_wasm_ns:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_instantiate]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .loop
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_wasm_inst
    jmp .loop

.mc_console:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_log]
    mov ecx, 3
    call str_eq
    test eax, eax
    jnz .cl_start
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call es_exec_ns_method
    jmp .loop
.cl_start:
    xor r15d, r15d
.cl_loop:
    cmp r15, [rsp + PF_ARGC]
    jae .cl_nl
    test r15d, r15d
    jz .cl_no_sp
    mov edi, STDERR_FD
    lea rsi, [rel s_sp]
    mov edx, 1
    call sys_write_all
.cl_no_sp:
    imul rax, r15, VAL_SIZE
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS + rax]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call val_to_str
    mov edi, STDERR_FD
    mov rsi, [rsp + PF_P1]
    mov rdx, [rsp + PF_L1]
    call sys_write_all
    inc r15d
    jmp .cl_loop
.cl_nl:
    mov edi, STDERR_FD
    lea rsi, [rel s_nl]
    mov edx, 1
    call sys_write_all
    jmp .loop

.mc_window:
    ; window.addEventListener("keydown"|"keyup", fn)
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_addEventListener]
    mov ecx, 16
    call str_eq
    test eax, eax
    jz .loop
.reg_key_lst:
    cmp qword [rsp + PF_ARGC], 2
    jb .loop
    cmp dword [rsp + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_FN
    jne .loop
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call val_to_str
    mov rdi, [rsp + PF_P1]
    mov rsi, [rsp + PF_L1]
    lea rdx, [rel s_keydown]
    mov ecx, 7
    call str_eq_ci
    mov r15d, 1
    test eax, eax
    jnz .rkl_add
    mov rdi, [rsp + PF_P1]
    mov rsi, [rsp + PF_L1]
    lea rdx, [rel s_keyup]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jz .loop
    mov r15d, 2
.rkl_add:
    mov eax, [rbx + VM_KEY_LST_CNT]
    cmp eax, VM_MAX_KEY_LSTS
    jae .loop
    inc dword [rbx + VM_KEY_LST_CNT]
    lea rcx, [rbx + VM_KEY_LSTS_OFF + rax * 8]
    mov [rcx + KLST_TYPE], r15d
    mov edx, [rsp + PF_ARGS + VAL_SIZE + VAL_DATA]
    mov [rcx + KLST_FN_IDX], edx
    jmp .loop

.mc_document:
    ; document.addEventListener(type, fn, opts) -> register both key & generalized DOM event listener!
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_addEventListener]
    mov ecx, 16
    call str_eq
    test eax, eax
    jz .mc_doc_es_first
    mov rdi, rbx
    mov esi, -1                 ; document
    mov rdx, rsp
    call es_add_ev_listener
    jmp .reg_key_lst
.mc_doc_es_first:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call es_doc_method
    test eax, eax
    jnz .loop

    cmp qword [rsp + PF_ARGC], 1
    jb .loop
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call val_to_str

    ; document.getElementById
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_getElementById]
    mov ecx, 14
    call str_eq
    test eax, eax
    jz .mc_qsel
    mov rdi, [rbx + VM_DOC]
    mov rsi, [rsp + PF_P1]
    mov rdx, [rsp + PF_L1]
    call dom_get_by_id
    test rax, rax
    js .loop
    mov dword [r12 + VAL_TYPE], JVT_NODE
    mov [r12 + VAL_DATA], rax
    jmp .loop

.mc_qsel:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_querySelector]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .mc_qsel_all
    mov rdi, [rbx + VM_DOC]
    mov rsi, [rsp + PF_P1]
    mov rdx, [rsp + PF_L1]
    lea rcx, [rsp + PF_SCRATCH]
    mov r8d, 1
    call es_qsa_split
    test rax, rax
    jle .loop
    mov eax, [rsp + PF_SCRATCH]
    mov dword [r12 + VAL_TYPE], JVT_NODE
    mov [r12 + VAL_DATA], rax
    jmp .loop

.mc_qsel_all:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_querySelectorAll]
    mov ecx, 16
    call str_eq
    test eax, eax
    jz .mc_create_el
    ; Allocate temporary 256 KB buffer (65,536 node IDs) so large DOMs (>256 matches) never truncate
    mov edi, 262144
    call mem_alloc_pages
    mov r13, rax                ; temp_buf (or 0 on OOM -> fallback to PF_SCRATCH)
    mov rdi, [rbx + VM_DOC]
    mov rsi, [rsp + PF_P1]
    mov rdx, [rsp + PF_L1]
    test r13, r13
    jz .qsa_fallback_buf
    mov rcx, r13
    mov r8d, 65536
    jmp .qsa_call_split
.qsa_fallback_buf:
    lea rcx, [rsp + PF_SCRATCH]
    mov r8d, 256
.qsa_call_split:
    call es_qsa_split
    mov r15, rax                ; match count
    mov rdi, rbx
    mov esi, r15d
    call vm_harr_new
    test eax, eax
    js .qsa_cleanup
    mov r14d, eax               ; arr_id
    mov dword [r12 + VAL_TYPE], JVT_ARR
    mov [r12 + VAL_DATA], rax
    xor ecx, ecx
.qsa_l:
    cmp rcx, r15
    jae .qsa_cleanup
    push rcx
    test r13, r13
    jz .qsa_load_fb
    mov eax, [r13 + rcx * 4]
    jmp .qsa_do_push
.qsa_load_fb:
    mov eax, [rsp + 8 + PF_SCRATCH + rcx * 4]
.qsa_do_push:
    sub rsp, 32
    mov dword [rsp + VAL_TYPE], JVT_NODE
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    mov rdx, rsp
    call vm_harr_push
    add rsp, 32
    pop rcx
    inc rcx
    jmp .qsa_l
.qsa_cleanup:
    test r13, r13
    jz .loop
    mov rdi, r13
    mov esi, 262144
    call mem_free_pages
    jmp .loop

.mc_create_el:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_createElement]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .loop
    mov rdi, [rsp + PF_P1]
    mov rsi, [rsp + PF_L1]
    call dom_tag_from_name
    mov r14d, eax               ; tag_id
    mov rdi, [rbx + VM_DOC]
    mov esi, NODE_ELEMENT
    mov edx, r14d
    call dom_create_node
    test rax, rax
    js .loop
    mov r15, rax                ; new node_idx
    ; If TAG_UNKNOWN (e.g. custom element <my-player>), store lowercase tag name in NODE_TEXT_PTR/LEN
    cmp r14d, TAG_UNKNOWN
    jne .ce_el_done
    mov rdi, [rbx + VM_DOC]
    lea rdi, [rdi + DOC_ARENA]
    mov rsi, [rsp + PF_P1]
    mov rdx, [rsp + PF_L1]
    call arena_strdup
    test rax, rax
    jz .ce_el_done
    mov rcx, [rsp + PF_L1]
    xor r8d, r8d
.ce_el_lc:
    cmp r8, rcx
    jae .ce_el_st
    movzx edx, byte [rax + r8]
    cmp dl, 'A'
    jb .ce_el_lcn
    cmp dl, 'Z'
    ja .ce_el_lcn
    or dl, 32
    mov [rax + r8], dl
.ce_el_lcn:
    inc r8
    jmp .ce_el_lc
.ce_el_st:
    mov rdi, [rbx + VM_DOC]
    mov rdx, [rdi + DOC_NODES_PTR]
    mov r8, r15
    shl r8, 7
    mov [rdx + r8 + NODE_TEXT_PTR], rax
    mov [rdx + r8 + NODE_TEXT_LEN], ecx
    mov rdi, rbx
    mov esi, r15d
    call es_ce_upgrade_if_defined
.ce_el_done:
    mov dword [r12 + VAL_TYPE], JVT_NODE
    mov [r12 + VAL_DATA], r15
    jmp .loop

.mc_node:
    mov r15d, [rsp + PF_OBJ + VAL_DATA]
    ; Honor custom-element methods & JS monkey-patches on Node.prototype/Element.prototype
    ; (e.g. Node.prototype.insertBefore/appendChild/removeChild, Element.prototype.setAttribute)!
    mov rdi, rbx
    mov esi, r15d
    call vm_get_node_expando
    test eax, eax
    js .mc_node_native
    sub rsp, 32
    mov rdi, rbx
    mov esi, eax
    mov rdx, r13
    mov rcx, r14
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .mc_node_no_ov
    cmp dword [rsp + VAL_TYPE], JVT_FN
    jne .mc_node_no_ov
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 32 + PF_OBJ]
    lea rcx, [rsp + 32 + PF_ARGS]
    mov r8d, [rsp + 32 + PF_ARGC]
    mov r9, r12
    call js_call_val
    add rsp, 32
    jmp .loop
.mc_node_no_ov:
    add rsp, 32
.mc_node_native:
    ; appendChild(child)
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_appendChild]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .mc_remchild
    cmp qword [rsp + PF_ARGC], 1
    jb .loop
    cmp dword [rsp + PF_ARGS + VAL_TYPE], JVT_NODE
    jne .loop
    mov rdi, rbx
    mov esi, r15d
    mov edx, [rsp + PF_ARGS + VAL_DATA]
    mov ecx, -1
    call es_dom_insert_before
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_childList]
    mov ecx, 9
    call vm_notify_mutation
    mov rdi, r12
    lea rsi, [rsp + PF_ARGS]
    call val_copy
    jmp .loop

.mc_remchild:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_removeChild]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .mc_getctx
    cmp qword [rsp + PF_ARGC], 1
    jb .loop
    cmp dword [rsp + PF_ARGS + VAL_TYPE], JVT_NODE
    jne .loop
    mov rdi, [rbx + VM_DOC]
    mov esi, r15d
    mov edx, [rsp + PF_ARGS + VAL_DATA]
    call dom_remove_child
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    mov rdi, rbx
    mov esi, [rsp + PF_ARGS + VAL_DATA]
    call es_ce_on_disconnect
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_childList]
    mov ecx, 9
    call vm_notify_mutation
    mov rdi, r12
    lea rsi, [rsp + PF_ARGS]
    call val_copy
    jmp .loop

.mc_getctx:
    ; canvasEl.getContext("2d" | "webgl" | "experimental-webgl")
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_getContext]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .mc_setattr
    ; Check if arg0 requests WebGL
    xor r14d, r14d              ; r14d = is_webgl (0=2d, 1=webgl)
    cmp qword [rsp + PF_ARGC], 1
    jb .gc_find
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call val_to_str
    mov rdi, [rsp + PF_P1]
    mov rsi, [rsp + PF_L1]
    lea rdx, [rel s_webgl]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .gc_is_gl
    mov rdi, [rsp + PF_P1]
    mov rsi, [rsp + PF_L1]
    lea rdx, [rel s_exp_webgl]
    mov ecx, 18
    call str_eq_ci
    test eax, eax
    jnz .gc_is_gl
    mov rdi, [rsp + PF_P1]
    mov rsi, [rsp + PF_L1]
    lea rdx, [rel s_webgpu]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jz .gc_find
    mov r14d, 2
    jmp .gc_find
.gc_is_gl:
    mov r14d, 1
.gc_find:
    mov edi, r15d
    call canvas_find_by_node
    test rax, rax
    jns .gc_have
    ; Parse width & height attrs (default 300x150)
    mov qword [rsp + PF_P2], 300
    mov qword [rsp + PF_L2], 150
    mov rdi, [rbx + VM_DOC]
    mov esi, r15d
    lea rdx, [rel s_width]
    mov ecx, 5
    lea r8, [rsp + PF_P1]
    lea r9, [rsp + PF_L1]
    call dom_get_attr
    test eax, eax
    jz .gc_h
    mov rdi, [rsp + PF_P1]
    mov rsi, [rsp + PF_L1]
    lea rdx, [rsp + PF_P2]
    call dec_to_i64
.gc_h:
    mov rdi, [rbx + VM_DOC]
    mov esi, r15d
    lea rdx, [rel s_height]
    mov ecx, 6
    lea r8, [rsp + PF_P1]
    lea r9, [rsp + PF_L1]
    call dom_get_attr
    test eax, eax
    jz .gc_mk
    mov rdi, [rsp + PF_P1]
    mov rsi, [rsp + PF_L1]
    lea rdx, [rsp + PF_L2]
    call dec_to_i64
.gc_mk:
    mov rsi, [rsp + PF_P2]
    cmp rsi, 1
    jge .gc_w1
    mov esi, 300
.gc_w1:
    cmp rsi, 2048
    jbe .gc_w2
    mov esi, 2048
.gc_w2:
    mov rdx, [rsp + PF_L2]
    cmp rdx, 1
    jge .gc_h1
    mov edx, 150
.gc_h1:
    cmp rdx, 2048
    jbe .gc_h2
    mov edx, 2048
.gc_h2:
    mov edi, r15d
    call canvas_create
    test rax, rax
    js .loop
.gc_have:
    cmp r14d, 2
    je .gc_ret_webgpu
    test r14d, r14d
    jnz .gc_ret_webgl
    mov dword [r12 + VAL_TYPE], JVT_CTX2D
    mov [r12 + VAL_DATA], rax
    jmp .loop
.gc_ret_webgpu:
    mov rdi, rbx
    mov esi, eax
    mov rdx, r12
    call es_webgpu_make_ctx
    jmp .loop
.gc_ret_webgl:
    mov r15, rax                ; canvas_idx
    mov rdi, r15
    xor esi, esi
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call canvas_get_info
    mov edi, r15d
    mov esi, [rsp + PF_P1]
    mov edx, [rsp + PF_L1]
    call webgl_init_canvas
    lea rcx, [rel g_webgl_clear_col]
    mov dword [rcx + r15 * 4], 0xFF000000
    mov dword [r12 + VAL_TYPE], JVT_WEBGL
    mov [r12 + VAL_DATA], r15
    jmp .loop

.mc_setattr:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_setAttribute]
    mov ecx, 12
    call str_eq
    test eax, eax
    jz .mc_getattr
    cmp qword [rsp + PF_ARGC], 2
    jb .loop
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call val_to_str
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp + PF_P2]
    lea rcx, [rsp + PF_L2]
    call val_to_str
    ; Capture previous attribute value for Custom Elements attributeChangedCallback
    sub rsp, 32
    mov qword [rsp + 0], 0
    mov qword [rsp + 8], 0
    mov rdi, [rbx + VM_DOC]
    mov esi, r15d
    mov rdx, [rsp + 32 + PF_P1]
    mov rcx, [rsp + 32 + PF_L1]
    lea r8, [rsp + 0]
    lea r9, [rsp + 8]
    call dom_get_attr
    mov [rsp + 16], eax         ; had_old
    mov rdi, [rbx + VM_DOC]
    mov esi, r15d
    mov rdx, [rsp + 32 + PF_P1]
    mov rcx, [rsp + 32 + PF_L1]
    mov r8, [rsp + 32 + PF_P2]
    mov r9, [rsp + 32 + PF_L2]
    call dom_set_attr
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    ; Fire Custom Element attributeChangedCallback if registered
    mov rdi, rbx
    mov esi, r15d
    mov rdx, [rsp + 32 + PF_P1]
    mov rcx, [rsp + 32 + PF_L1]
    mov r8, [rsp + 0]
    mov r9, [rsp + 8]
    cmp dword [rsp + 16], 0
    jne .sa_old_ok
    xor r8d, r8d
    xor r9d, r9d
.sa_old_ok:
    push qword [rsp + 32 + PF_L2]
    push qword [rsp + 40 + PF_P2]
    call es_ce_on_attr
    add rsp, 16
    ; If setting "src" on <video>/<audio>, check MSE blob:assemblium/<id> binding!
    mov rdi, [rsp + 32 + PF_P1]
    mov rsi, [rsp + 32 + PF_L1]
    lea rdx, [rel s_src]
    mov ecx, 3
    call str_eq_ci
    test eax, eax
    jz .sa_mut
    mov rdi, rbx
    mov esi, r15d
    mov rdx, [rsp + 32 + PF_P2]
    mov rcx, [rsp + 32 + PF_L2]
    call es_mse_on_video_src
.sa_mut:
    add rsp, 32
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_attributes]
    mov ecx, 10
    call vm_notify_mutation
    jmp .loop

.mc_getattr:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_getAttribute]
    mov ecx, 12
    call str_eq
    test eax, eax
    jz .mc_addlst
    cmp qword [rsp + PF_ARGC], 1
    jb .loop
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call val_to_str
    mov rdi, [rbx + VM_DOC]
    mov esi, r15d
    mov rdx, [rsp + PF_P1]
    mov rcx, [rsp + PF_L1]
    lea r8, [rsp + PF_P2]
    lea r9, [rsp + PF_L2]
    call dom_get_attr
    test eax, eax
    jz .loop
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov rax, [rsp + PF_P2]
    mov [r12 + VAL_DATA], rax
    mov rax, [rsp + PF_L2]
    mov [r12 + VAL_LEN], rax
    jmp .loop

.mc_addlst:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_addEventListener]
    mov ecx, 16
    call str_eq
    test eax, eax
    jz .mc_node_p5
    ; Register in generalized W3C bubbling/capturing listener registry (ALL event types!)
    mov rdi, rbx
    mov esi, r15d
    mov rdx, rsp
    call es_add_ev_listener
    jmp .loop

.mc_node_p5:
    ; Phase 6 full DOM methods (insertBefore, replaceChild, cloneNode, remove, contains, removeAttribute, hasAttribute, setAttributeNS, removeEventListener, dispatchEvent, matches, closest, getBoundingClientRect, click, etc.)
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call es_dom_method
    test eax, eax
    jnz .loop
    ; el.attachShadow({mode:"open"}) & el.querySelector(sel)
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_attachShadow]
    mov ecx, 12
    call str_eq
    test eax, eax
    jz .mc_node_qs
    mov rdi, rbx
    mov esi, r15d
    mov rdx, r12
    mov rcx, rsp
    call vm_attach_shadow
    jmp .loop
.mc_node_qs:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_querySelector]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .loop
    cmp qword [rsp + PF_ARGC], 1
    jb .loop
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call val_to_str
    mov rdi, [rbx + VM_DOC]
    mov rsi, [rsp + PF_P1]
    mov rdx, [rsp + PF_L1]
    call dom_query_selector
    test rax, rax
    js .loop
    mov dword [r12 + VAL_TYPE], JVT_NODE
    mov [r12 + VAL_DATA], rax
    jmp .loop

; --- Tagged Template Literal: tag`s0 ${e1} s1` ---
.do_tagged_tmpl:
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov r13, [rbx + VM_TOK_PTR]
    mov r14, [rbx + VM_TOK_LEN]
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    lea rdi, [rsp + PF_OBJ]
    mov rsi, r12
    call val_copy
    mov rdi, r12
    call val_set_null
    mov rdi, rbx
    lea rsi, [rsp + PF_OBJ]
    mov rdx, r13
    mov rcx, r14
    mov r8, r12
    call vm_eval_tagged_tmpl
    jmp .loop

; --- Direct Call: fn(args...) ---
.do_call:
    ; Preserve receiver `this` for `obj.method?.(args)` and `obj[k](args)`
    mov dword [rsp + PF_LV + VAL_TYPE], JVT_NULL
    mov eax, [rbx + VM_LAST_LV + LV_KIND]
    cmp eax, LV_NODE_PROP
    je .dc_this_node
    cmp eax, LV_OBJ_PROP
    je .dc_this_obj
    jmp .dc_clr_lv
.dc_this_node:
    mov dword [rsp + PF_LV + VAL_TYPE], JVT_NODE
    mov eax, [rbx + VM_LAST_LV + LV_NODE_IDX]
    mov [rsp + PF_LV + VAL_DATA], rax
    jmp .dc_clr_lv
.dc_this_obj:
    mov dword [rsp + PF_LV + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_LAST_LV + LV_NODE_IDX]
    mov [rsp + PF_LV + VAL_DATA], rax
.dc_clr_lv:
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov eax, [rbx + VM_IN_NEW]
    mov [rsp + PF_IS_NEW], eax
    mov dword [rbx + VM_IN_NEW], 0
    lea rdi, [rsp + PF_OBJ]
    mov rsi, r12
    call val_copy
    mov rdi, r12
    call val_set_null
    call .parse_arg_list
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop

    cmp dword [rsp + PF_OBJ + VAL_TYPE], JVT_OBJ
    jne .chk_user_fn
    mov rax, [rsp + PF_OBJ + VAL_DATA]
    cmp rax, OBJ_FETCH_FN
    je .call_fetch
    cmp rax, OBJ_SETTIMEOUT_FN
    je .call_setto
    cmp rax, OBJ_RAF_FN
    je .call_raf
    cmp rax, OBJ_PARSEINT_FN
    je .call_pint
    cmp rax, OBJ_PARSEFLOAT_FN
    je .call_pflt
    cmp rax, OBJ_UINT8ARRAY_CTOR
    je .call_u8
    cmp rax, OBJ_JIT_BENCH
    je .call_jit_bench
    cmp rax, OBJ_WEBSOCKET_CTOR
    je .call_ws_ctor
    cmp rax, OBJ_AUDIOCTX_CTOR
    je .call_audioctx_ctor
    cmp rax, OBJ_OFFLINEAUDIO_CT
    je .call_offlineaudio_ctor
    ; Try Phase 6 constructors & global functions first!
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call es_exec_ctor
    test eax, eax
    jnz .loop
    mov rax, [rsp + PF_OBJ + VAL_DATA]
    cmp rax, OBJ_PROMISE_CTOR
    jb .loop
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_p5_ctor
    jmp .loop

.call_ws_ctor:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_ws_ctor
    jmp .loop

.call_audioctx_ctor:
    mov dword [r12 + VAL_TYPE], JVT_AUDIOCTX
    mov qword [r12 + VAL_DATA], 44100
    jmp .loop

.call_offlineaudio_ctor:
    mov eax, 44100
    cmp qword [rsp + PF_ARGC], 3
    jb .oac_set
    lea rdi, [rsp + PF_ARGS + VAL_SIZE * 2]
    call val_to_int
    cmp rax, 8000
    jl .oac_def
    cmp rax, 192000
    jle .oac_set
.oac_def:
    mov eax, 44100
.oac_set:
    mov dword [r12 + VAL_TYPE], JVT_AUDIOCTX
    mov [r12 + VAL_DATA], rax
    jmp .loop

.call_fetch:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_fetch
    jmp .loop

.call_setto:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_settimeout
    jmp .loop

.call_raf:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_exec_raf
    jmp .loop

.call_pint:
    cmp qword [rsp + PF_ARGC], 1
    jb .loop
    lea rdi, [rsp + PF_ARGS]
    call val_to_int
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop

.call_pflt:
    cmp qword [rsp + PF_ARGC], 1
    jb .loop
    lea rdi, [rsp + PF_ARGS]
    call val_to_f64
    mov dword [r12 + VAL_TYPE], JVT_FLOAT
    movsd [r12 + VAL_DATA], xmm0
    jmp .loop

.call_u8:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    xor ecx, ecx                ; kind 0 = Uint8Array
    call vm_exec_typed_ctor
    jmp .loop

.call_jit_bench:
    lea rdi, [rsp + PF_P1]
    lea rsi, [rsp + PF_L1]
    lea rdx, [rsp + PF_P2]
    lea rcx, [rsp + PF_L2]
    call js_jit_bench
    mov dword [rbx + VM_JIT_USED], 1
    mov dword [rel g_js_jit_used], 1
    lea r13, [rsp + PF_SCRATCH]
    mov rdi, r13
    lea rsi, [rel s_jb_1]
    mov edx, 8
    call mem_copy
    add r13, 8
    mov rdi, [rsp + PF_P1]
    mov rsi, r13
    call i64_to_dec
    add r13, rax
    mov rdi, r13
    lea rsi, [rel s_jb_2]
    mov edx, 18
    call mem_copy
    add r13, 18
    mov rdi, [rsp + PF_L1]
    mov rsi, r13
    call i64_to_dec
    add r13, rax
    mov rdi, r13
    lea rsi, [rel s_jb_3]
    mov edx, 5
    call mem_copy
    add r13, 5
    mov rax, [rsp + PF_P1]
    mov rcx, [rsp + PF_L1]
    cmp rcx, 1
    jae .jb_div
    mov ecx, 1
.jb_div:
    xor edx, edx
    div rcx
    mov rdi, rax
    mov rsi, r13
    call i64_to_dec
    add r13, rax
    mov rdi, r13
    lea rsi, [rel s_jb_4]
    mov edx, 18
    call mem_copy
    add r13, 18
    mov rdi, [rsp + PF_L2]
    mov rsi, r13
    call i64_to_dec
    add r13, rax
    mov byte [r13], ')'
    inc r13
    lea rsi, [rsp + PF_SCRATCH]
    mov rdx, r13
    sub rdx, rsi
    mov rdi, rbx
    push rdx
    call vm_arena_strdup
    pop rcx
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov [r12 + VAL_DATA], rax
    mov [r12 + VAL_LEN], rcx
    jmp .loop

.chk_user_fn:
    cmp dword [rsp + PF_OBJ + VAL_TYPE], JVT_HOBJ
    je .chk_class_call
    cmp dword [rsp + PF_OBJ + VAL_TYPE], JVT_NATIVE_FN
    je .call_native_direct
    cmp dword [rsp + PF_OBJ + VAL_TYPE], JVT_FN
    jne .loop
    cmp dword [rsp + PF_IS_NEW], 0
    jne .call_fn_new
    mov rdi, rbx
    lea rsi, [rsp + PF_OBJ]
    xor edx, edx
    cmp dword [rsp + PF_LV + VAL_TYPE], JVT_NULL
    je .cuf_nothis
    lea rdx, [rsp + PF_LV]
.cuf_nothis:
    lea rcx, [rsp + PF_ARGS]
    mov r8d, [rsp + PF_ARGC]
    mov r9, r12
    call js_call_val
    jmp .loop
.call_native_direct:
    mov rdi, rbx
    mov esi, [rsp + PF_OBJ + VAL_DATA]
    xor edx, edx
    cmp dword [rsp + PF_LV + VAL_TYPE], JVT_NULL
    je .cnd_nothis
    lea rdx, [rsp + PF_LV]
.cnd_nothis:
    lea rcx, [rsp + PF_ARGS]
    mov r8d, [rsp + PF_ARGC]
    mov r9, r12
    call es_call_native_fn
    jmp .loop
.call_fn_new:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_instantiate_fn
    jmp .loop
.chk_class_call:
    ; Check Proxy apply trap vs ES6 class constructor
    mov eax, [rsp + PF_OBJ + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .loop
    imul rcx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_PROXY
    jz .do_inst_cls
    mov rdi, rbx
    lea rsi, [rsp + PF_OBJ]
    xor edx, edx
    lea rcx, [rsp + PF_ARGS]
    mov r8d, [rsp + PF_ARGC]
    mov r9, r12
    call js_call_val
    jmp .loop
.do_inst_cls:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call vm_instantiate_class
    jmp .loop

.parse_arg_list:
    mov rdi, rbx
    call js_lex_next
    mov qword [rsp + 8 + PF_ARGC], 0
.pal_loop:
    cmp dword [rbx + VM_ERROR], 0
    jne .pal_ret
    cmp dword [rbx + VM_TOK_KIND], TOK_RPAREN
    je .pal_end
    cmp dword [rbx + VM_TOK_KIND], TOK_EOF
    je .pal_err
    ; Support spread argument: fn(...arr)
    cmp dword [rbx + VM_TOK_KIND], TOK_DOTDOTDOT
    jne .pal_norm
    mov rdi, rbx
    call js_lex_next
    sub rsp, 32
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
    cmp dword [rbx + VM_SKIPPING], 0
    jne .pal_sp_end
    cmp dword [rsp + VAL_TYPE], JVT_ARR
    je .pal_sp_have_arr
    ; General spread (`...arguments`, `...Set`, `...String`, array-like objects)
    mov rdi, rbx
    mov esi, 4
    call vm_harr_new
    test eax, eax
    js .pal_sp_end
    mov r8d, eax
    push r8
    mov rdi, rbx
    mov esi, r8d
    lea rdx, [rsp + 8]
    call vm_harr_push_spread
    pop r8
    jmp .pal_sp_from_r8
.pal_sp_have_arr:
    mov r8d, [rsp + VAL_DATA]
.pal_sp_from_r8:
    shl r8, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r9d, [r11 +  r8 + HARR_LEN]
    pop r11
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r10, [r11 +  r8 + HARR_DATA]
    pop r11
    xor ecx, ecx
.pal_sp_l:
    cmp ecx, r9d
    jae .pal_sp_end
    mov rax, [rsp + 32 + 8 + PF_ARGC]
    cmp rax, FN_MAX_PARAMS
    jae .pal_sp_end
    imul rdx, rax, VAL_SIZE
    imul r11, rcx, VAL_SIZE
    push rcx
    push r9
    push r10
    lea rdi, [rsp + 24 + 32 + 8 + PF_ARGS + rdx]
    lea rsi, [r10 + r11]
    call val_copy
    pop r10
    pop r9
    pop rcx
    inc qword [rsp + 32 + 8 + PF_ARGC]
    inc ecx
    jmp .pal_sp_l
.pal_sp_end:
    add rsp, 32
    jmp .pal_comma
.pal_norm:
    mov rax, [rsp + 8 + PF_ARGC]
    cmp rax, FN_MAX_PARAMS
    jae .pal_discard
    imul rcx, rax, VAL_SIZE
    lea rsi, [rsp + 8 + PF_ARGS + rcx]
    mov rdi, rbx
    call js_parse_assign
    inc qword [rsp + 8 + PF_ARGC]
    jmp .pal_comma
.pal_discard:
    sub rsp, 24
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
    add rsp, 24
.pal_comma:
    cmp dword [rbx + VM_TOK_KIND], TOK_COMMA
    jne .pal_loop
    mov rdi, rbx
    call js_lex_next
    jmp .pal_loop
.pal_end:
    mov rdi, rbx
    call js_lex_next
    ret
.pal_err:
    mov rdi, rbx
    lea rsi, [rel err_unexpected]
    call vm_set_error
.pal_ret:
    ret

.done:
    add rsp, PF_FRAME
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Unary Expressions: !, -, +, ~, ++, --, typeof
; ============================================================================
js_parse_unary:
    push rbx
    push r12
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi

    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_BANG
    je .u_bang
    cmp eax, TOK_MINUS
    je .u_minus
    cmp eax, TOK_PLUS
    je .u_plus
    cmp eax, TOK_BITNOT
    je .u_bnot
    cmp eax, TOK_PLUSPLUS
    je .u_inc
    cmp eax, TOK_MINUSMINUS
    je .u_dec
    cmp eax, KW_TYPEOF
    je .u_typeof
    cmp eax, KW_VOID
    je .u_void
    cmp eax, KW_DELETE
    je .u_delete
    cmp eax, KW_AWAIT
    je .u_await

    mov rdi, rbx
    mov rsi, r12
    call js_parse_postfix
    jmp .done

.u_void:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, r12
    call js_parse_unary
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov rdi, r12
    call val_set_null
    jmp .done

.u_delete:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, r12
    call js_parse_unary
    cmp dword [rbx + VM_SKIPPING], 0
    jne .ud_true
    mov eax, [rbx + VM_LAST_LV + LV_KIND]
    cmp eax, LV_OBJ_PROP
    jne .ud_fn
    mov rdi, rbx
    mov esi, [rbx + VM_LAST_LV + LV_NODE_IDX]
    mov rdx, [rbx + VM_LAST_LV + LV_NAME_PTR]
    mov rcx, [rbx + VM_LAST_LV + LV_NAME_LEN]
    call vm_hobj_delete
    jmp .ud_true
.ud_fn:
    cmp eax, LV_FN_PROP
    jne .ud_node
    mov rdi, rbx
    mov esi, [rbx + VM_LAST_LV + LV_NODE_IDX]
    call vm_get_fn_obj
    test eax, eax
    js .ud_true
    mov rdi, rbx
    mov esi, eax
    mov rdx, [rbx + VM_LAST_LV + LV_NAME_PTR]
    mov rcx, [rbx + VM_LAST_LV + LV_NAME_LEN]
    call vm_hobj_delete
    jmp .ud_true
.ud_node:
    cmp eax, LV_NODE_PROP
    jne .ud_true
    mov rdi, rbx
    mov esi, [rbx + VM_LAST_LV + LV_NODE_IDX]
    call vm_get_node_expando
    test eax, eax
    js .ud_true
    mov rdi, rbx
    mov esi, eax
    mov rdx, [rbx + VM_LAST_LV + LV_NAME_PTR]
    mov rcx, [rbx + VM_LAST_LV + LV_NAME_LEN]
    call vm_hobj_delete
.ud_true:
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov dword [r12 + VAL_TYPE], JVT_BOOL
    mov qword [r12 + VAL_DATA], 1
    jmp .done

.u_await:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, r12
    call js_parse_unary
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    cmp dword [rbx + VM_SKIPPING], 0
    jne .done
    mov rdi, rbx
    mov rsi, r12
    call vm_await_val
    jmp .done

.u_bang:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, r12
    call js_parse_unary
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov rdi, r12
    call val_is_truthy
    xor eax, 1
    mov dword [r12 + VAL_TYPE], JVT_BOOL
    mov [r12 + VAL_DATA], rax
    jmp .done

.u_minus:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, r12
    call js_parse_unary
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    cmp dword [rbx + VM_SKIPPING], 0
    jne .done
    cmp dword [r12 + VAL_TYPE], JVT_FLOAT
    je .um_flt
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    je .um_obj
    mov rdi, r12
    call val_to_int
    neg rax
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .done
.um_obj:
    mov rdi, rbx
    mov rsi, r12
    call vm_val_to_num_f64
    xorpd xmm0, [rel f64_sign_mask]
    mov dword [r12 + VAL_TYPE], JVT_FLOAT
    movsd [r12 + VAL_DATA], xmm0
    jmp .done
.um_flt:
    movsd xmm0, [r12 + VAL_DATA]
    xorpd xmm0, [rel f64_sign_mask]
    movsd [r12 + VAL_DATA], xmm0
    jmp .done

.u_plus:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, r12
    call js_parse_unary
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    cmp dword [rbx + VM_SKIPPING], 0
    jne .done
    cmp dword [r12 + VAL_TYPE], JVT_FLOAT
    je .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    je .up_obj
    mov rdi, r12
    call val_to_int
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .done
.up_obj:
    mov rdi, rbx
    mov rsi, r12
    call vm_val_to_num_f64
    mov dword [r12 + VAL_TYPE], JVT_FLOAT
    movsd [r12 + VAL_DATA], xmm0
    jmp .done

.u_bnot:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, r12
    call js_parse_unary
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov rdi, r12
    call val_to_int
    not rax
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .done

.u_inc:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, r12
    call js_parse_unary
    cmp dword [rbx + VM_SKIPPING], 0
    jne .done
    mov rdi, rsp
    lea rsi, [rbx + VM_LAST_LV]
    call val_copy
    mov rdi, r12
    call val_to_int
    inc rax
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call js_lval_store
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    jmp .done

.u_dec:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, r12
    call js_parse_unary
    cmp dword [rbx + VM_SKIPPING], 0
    jne .done
    mov rdi, rsp
    lea rsi, [rbx + VM_LAST_LV]
    call val_copy
    mov rdi, r12
    call val_to_int
    dec rax
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call js_lval_store
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    jmp .done

.u_typeof:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, r12
    call js_parse_unary
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov eax, [r12 + VAL_TYPE]
    cmp eax, JVT_INT
    je .to_num
    cmp eax, JVT_FLOAT
    je .to_num
    cmp eax, JVT_STR
    je .to_str
    cmp eax, JVT_BOOL
    je .to_bool
    cmp eax, JVT_FN
    je .to_fn
    cmp eax, JVT_NATIVE_FN
    je .to_fn
    cmp eax, JVT_SYMBOL
    je .to_sym
    cmp eax, JVT_BIGINT
    je .to_bi
    cmp eax, JVT_NULL
    je .to_null_u
    cmp eax, JVT_HOBJ
    je .to_chk_cls
    cmp eax, JVT_OBJ
    jne .to_obj
    ; Built-in constructors & global functions have typeof === "function"!
    mov rcx, [r12 + VAL_DATA]
    cmp rcx, OBJ_FETCH_FN
    jb .to_obj
    cmp rcx, OBJ_LOCALSTORAGE
    je .to_obj
    cmp rcx, OBJ_AUDIO_DEST
    je .to_obj
    cmp rcx, 38                 ; OBJ_REFLECT_NS
    je .to_obj
    cmp rcx, 52                 ; OBJ_PERF_NS
    je .to_obj
    cmp rcx, 60                 ; OBJ_HISTORY_NS..OBJ_INDEXEDDB_NS (60..66)
    jb .to_fn
    cmp rcx, 66
    jbe .to_obj
    cmp rcx, OBJ_DATASET
    je .to_obj
    cmp rcx, 91                 ; 91..96 = NAVIGATOR_GPU, CHROME_*, CUSTOMELEMS, TRUSTEDTYPES
    jb .to_fn
    cmp rcx, 96
    jbe .to_obj
    cmp rcx, 98                 ; OBJ_TRUSTEDTYPES (98)
    je .to_obj
    jmp .to_fn
.to_chk_cls:
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .to_obj
    imul rcx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_CLASS
    jnz .to_fn
    jmp .to_obj
.to_obj:
    lea rax, [rel s_typeof_obj]
    mov ecx, 6
    jmp .to_set
.to_null_u:
    cmp qword [r12 + VAL_DATA], 1
    je .to_obj                  ; typeof null === "object"!
    lea rax, [rel s_typeof_undef]
    mov ecx, 9
    jmp .to_set
.to_sym:
    lea rax, [rel s_typeof_sym]
    mov ecx, 6
    jmp .to_set
.to_bi:
    lea rax, [rel s_typeof_bigint]
    mov ecx, 6
    jmp .to_set
.to_num:
    lea rax, [rel s_typeof_num]
    mov ecx, 6
    jmp .to_set
.to_str:
    lea rax, [rel s_typeof_str]
    mov ecx, 6
    jmp .to_set
.to_bool:
    lea rax, [rel s_typeof_bool]
    mov ecx, 7
    jmp .to_set
.to_fn:
    lea rax, [rel s_typeof_fn]
    mov ecx, 8
.to_set:
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov [r12 + VAL_DATA], rax
    mov [r12 + VAL_LEN], rcx

.done:
    add rsp, 32
    pop r12
    pop rbx
    ret

; ============================================================================
; Exponentiation: ** (right-associative, supports int & BigInt)
; ============================================================================
js_parse_pow:
    push rbx
    push r12
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    call js_parse_unary
    cmp dword [rbx + VM_TOK_KIND], TOK_POW
    jne .done
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_pow
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    cmp dword [rbx + VM_SKIPPING], 0
    jne .done
    mov r8d, [r12 + VAL_TYPE]
    push r8
    mov rdi, r12
    call val_to_int
    push rax
    lea rdi, [rsp + 16]
    call val_to_int
    mov r9, rax
    pop r8
    pop r10                     ; orig type
    mov rax, 1
    test r9, r9
    js .p_zero
.p_l:
    test r9, r9
    jz .p_st
    test r9, 1
    jz .p_sq
    imul rax, r8
.p_sq:
    imul r8, r8
    shr r9, 1
    jmp .p_l
.p_zero:
    xor eax, eax
.p_st:
    cmp r10d, JVT_BIGINT
    je .p_bi
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .done
.p_bi:
    mov dword [r12 + VAL_TYPE], JVT_BIGINT
    mov [r12 + VAL_DATA], rax
.done:
    add rsp, 32
    pop r12
    pop rbx
    ret

; ============================================================================
; Multiplicative: *, /, % (int/BigInt fast-path + automatic SSE2 float promotion)
; ============================================================================
js_parse_mul:
    push rbx
    push r12
    push r13
    sub rsp, 48                 ; [rsp..23]=rhs, [rsp+24]=f1, [rsp+32]=f2
    mov rbx, rdi
    mov r12, rsi
    call js_parse_pow
.loop:
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_STAR
    je .op
    cmp eax, TOK_SLASH
    je .op
    cmp eax, TOK_PERCENT
    je .op
    jmp .done
.op:
    mov r13d, eax
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_pow
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop

    cmp dword [r12 + VAL_TYPE], JVT_FLOAT
    je .flt_op
    cmp dword [rsp + VAL_TYPE], JVT_FLOAT
    je .flt_op
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    je .flt_op
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    je .flt_op

    ; Integer fast path
    mov rdi, r12
    call val_to_int
    push rax
    lea rdi, [rsp + 8]
    call val_to_int
    mov rcx, rax
    pop rax
    cmp r13d, TOK_STAR
    je .do_mul
    test rcx, rcx
    jz .div0
    mov r8, rax
    cqo
    idiv rcx
    cmp r13d, TOK_SLASH
    je .chk_exact_div
    mov rax, rdx                ; modulo
    jmp .store_int
.chk_exact_div:
    test rdx, rdx
    jz .store_int
    ; Non-exact integer division -> promote to IEEE-754 double!
    cvtsi2sd xmm0, r8
    cvtsi2sd xmm1, rcx
    divsd xmm0, xmm1
    mov dword [r12 + VAL_TYPE], JVT_FLOAT
    movsd [r12 + VAL_DATA], xmm0
    jmp .loop
.div0:
    xor eax, eax
    jmp .store_int
.do_mul:
    imul rax, rcx
.store_int:
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop

.flt_op:
    mov rdi, rbx
    mov rsi, r12
    call vm_val_to_num_f64
    movsd [rsp + 24], xmm0
    mov rdi, rbx
    mov rsi, rsp
    call vm_val_to_num_f64
    movsd xmm1, xmm0
    movsd xmm0, [rsp + 24]
    cmp r13d, TOK_STAR
    je .fmul
    cmp r13d, TOK_SLASH
    je .fdiv
    ; Float modulo: a - trunc(a/b)*b
    xorpd xmm2, xmm2
    ucomisd xmm1, xmm2
    je .fzero
    movsd xmm2, xmm0
    divsd xmm2, xmm1
    cvttsd2si rax, xmm2
    cvtsi2sd xmm2, rax
    mulsd xmm2, xmm1
    subsd xmm0, xmm2
    jmp .store_flt
.fzero:
    xorpd xmm0, xmm0
    jmp .store_flt
.fmul:
    mulsd xmm0, xmm1
    jmp .store_flt
.fdiv:
    divsd xmm0, xmm1
.store_flt:
    mov dword [r12 + VAL_TYPE], JVT_FLOAT
    movsd [r12 + VAL_DATA], xmm0
    jmp .loop
.done:
    add rsp, 48
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Additive: + (string concat OR float/int add), - (float/int sub)
; ============================================================================
js_parse_add:
    push rbx
    push r12
    push r13
    sub rsp, 64
    mov rbx, rdi
    mov r12, rsi
    call js_parse_mul
.loop:
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_PLUS
    je .op
    cmp eax, TOK_MINUS
    je .op
    jmp .done
.op:
    mov r13d, eax
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_mul
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop

    cmp r13d, TOK_MINUS
    je .do_sub
    ; ES ToPrimitive for JVT_HOBJ operands on '+' (valueOf / toString; Date prefers toString!)
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .add_p2
    mov rdi, rbx
    mov rsi, r12
    call vm_to_primitive_in_place
.add_p2:
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    jne .add_chk_t
    mov rdi, rbx
    mov rsi, rsp
    call vm_to_primitive_in_place
.add_chk_t:
    cmp dword [r12 + VAL_TYPE], JVT_STR
    je .do_concat
    cmp dword [rsp + VAL_TYPE], JVT_STR
    je .do_concat
    cmp dword [r12 + VAL_TYPE], JVT_FLOAT
    je .flt_addsub
    cmp dword [rsp + VAL_TYPE], JVT_FLOAT
    je .flt_addsub

    mov eax, [r12 + VAL_TYPE]
    push rax
    mov rdi, r12
    call val_to_int
    push rax
    lea rdi, [rsp + 16]
    call val_to_int
    pop rcx
    add rax, rcx
    pop rcx
    cmp ecx, JVT_BIGINT
    je .add_bi
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop
.add_bi:
    mov dword [r12 + VAL_TYPE], JVT_BIGINT
    mov [r12 + VAL_DATA], rax
    jmp .loop

.do_sub:
    cmp dword [r12 + VAL_TYPE], JVT_FLOAT
    je .flt_addsub
    cmp dword [rsp + VAL_TYPE], JVT_FLOAT
    je .flt_addsub
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    je .flt_addsub
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    je .flt_addsub
    mov eax, [r12 + VAL_TYPE]
    push rax
    mov rdi, r12
    call val_to_int
    push rax
    lea rdi, [rsp + 16]
    call val_to_int
    mov rcx, rax
    pop rax
    sub rax, rcx
    pop rcx
    cmp ecx, JVT_BIGINT
    je .add_bi
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop

.flt_addsub:
    mov rdi, rbx
    mov rsi, r12
    call vm_val_to_num_f64
    movsd [rsp + 24], xmm0
    mov rdi, rbx
    mov rsi, rsp
    call vm_val_to_num_f64
    movsd xmm1, xmm0
    movsd xmm0, [rsp + 24]
    cmp r13d, TOK_MINUS
    je .fsub
    addsd xmm0, xmm1
    jmp .fst
.fsub:
    subsd xmm0, xmm1
.fst:
    mov dword [r12 + VAL_TYPE], JVT_FLOAT
    movsd [r12 + VAL_DATA], xmm0
    jmp .loop

.do_concat:
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rsp + 24]
    lea rcx, [rsp + 32]
    call val_to_str
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 40]
    lea rcx, [rsp + 48]
    call val_to_str
    mov rsi, [rsp + 32]
    add rsi, [rsp + 48]
    inc rsi
    mov rdi, rbx
    call vm_arena_alloc
    test rax, rax
    jz .done
    push rax
    mov rdi, rax
    mov rsi, [rsp + 24 + 8]
    mov rdx, [rsp + 32 + 8]
    call mem_copy
    mov rdi, [rsp]
    add rdi, [rsp + 32 + 8]
    mov rsi, [rsp + 40 + 8]
    mov rdx, [rsp + 48 + 8]
    call mem_copy
    pop rax
    mov rcx, [rsp + 32]
    add rcx, [rsp + 48]
    mov byte [rax + rcx], 0
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov [r12 + VAL_DATA], rax
    mov [r12 + VAL_LEN], rcx
    jmp .loop
.done:
    add rsp, 64
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Bitwise Shifts: <<, >>, >>>
; ============================================================================
js_parse_shift:
    push rbx
    push r12
    push r13
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    call js_parse_add
.loop:
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_SHL
    je .op
    cmp eax, TOK_SAR
    je .op
    cmp eax, TOK_SHR
    je .op
    jmp .done
.op:
    mov r13d, eax
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_add
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    mov rdi, r12
    call val_to_int
    push rax
    lea rdi, [rsp + 8]
    call val_to_int
    mov rcx, rax
    pop rax
    cmp r13d, TOK_SHL
    je .s_shl
    cmp r13d, TOK_SAR
    je .s_sar
    shr eax, cl                 ; unsigned 32-bit >>> (zero-extends to rax)
    jmp .s_st
.s_shl:
    shl rax, cl
    jmp .s_st
.s_sar:
    sar rax, cl
.s_st:
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop
.done:
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Relational: <, <=, >, >=, in, instanceof (float/string/prototype-aware)
; ============================================================================
js_parse_rel:
    push rbx
    push r12
    push r13
    sub rsp, 80                 ; [rsp..23]=rhs, [rsp+24..47]=tmp, [rsp+48]=p, [rsp+56]=l
    mov rbx, rdi
    mov r12, rsi
    call js_parse_shift
.loop:
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_LT
    je .op
    cmp eax, TOK_LE
    je .op
    cmp eax, TOK_GT
    je .op
    cmp eax, TOK_GE
    je .op
    cmp eax, KW_IN
    je .op_in
    cmp eax, KW_INSTANCEOF
    je .op_inst
    jmp .done

.op_in:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_shift
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rsp + 48]
    lea rcx, [rsp + 56]
    call val_to_str
    xor eax, eax
    mov ecx, [rsp + VAL_TYPE]
    cmp ecx, JVT_HOBJ
    je .in_hobj
    cmp ecx, JVT_ARR
    je .in_arr
    cmp ecx, JVT_NODE
    je .in_node
    cmp ecx, JVT_OBJ
    je .in_obj
    jmp .set_b
.in_obj:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, [rsp + 48]
    mov rcx, [rsp + 56]
    lea r8, [rsp + 24]
    call es_get_obj_prop
    test eax, eax
    jnz .set_b
    ; On window / globalThis (OBJ_WINDOW), also check built-in globals (IntersectionObserver, ResizeObserver, etc.)!
    cmp qword [rsp + VAL_DATA], OBJ_WINDOW
    jne .set_b
    mov rdi, [rsp + 48]
    mov rsi, [rsp + 56]
    call es_lookup_builtin
    test eax, eax
    setnz al
    movzx eax, al
    jmp .set_b
.in_hobj:
    mov r13d, [rsp + VAL_DATA]
    mov dword [rsp + 64], 32    ; max prototype chain walk depth (deep mixin chains)
.in_hobj_walk:
    cmp r13d, VM_MAX_OBJS
    jae .set_b
    imul rcx, r13, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_PROXY
    jz .in_hobj_get
    ; Proxy `has` trap (supports JVT_NODE / JVT_HOBJ / etc. via "__ptgt__")
    sub rsp, 96
    push rcx
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_ptgt_vm]
    mov ecx, 8
    lea r8, [rsp + 8]           ; [rsp..23] = target val
    call vm_hobj_get_raw
    pop rcx
    test eax, eax
    jnz .inh_got_t
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov rax, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
.inh_got_t:
    mov esi, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2]
    cmp esi, VM_MAX_OBJS
    jae .inh_pfwd
    push rcx
    mov rdi, rbx
    lea rdx, [rel s_has]
    mov ecx, 3
    lea r8, [rsp + 8 + 96 + 24]
    call vm_hobj_get_raw
    pop rcx
    test eax, eax
    jz .inh_pfwd
    mov dword [rsp + 24 + VAL_TYPE], JVT_STR
    mov rax, [rsp + 96 + 48]
    mov [rsp + 24 + VAL_DATA], rax
    mov rax, [rsp + 96 + 56]
    mov [rsp + 24 + VAL_LEN], rax
    ; this = handler HOBJ in [rsp + 48..71]
    mov dword [rsp + 48 + VAL_TYPE], JVT_HOBJ
    mov rax, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2]
    mov [rsp + 48 + VAL_DATA], rax
    mov qword [rsp + 48 + VAL_LEN], 0
    mov rdi, rbx
    lea rsi, [rsp + 96 + 24]
    lea rdx, [rsp + 48]         ; this = handler!
    mov rcx, rsp
    mov r8d, 2
    lea r9, [rsp + 72]
    call js_call_val
    lea rdi, [rsp + 72]
    call val_is_truthy
    add rsp, 96
    jmp .set_b
.inh_pfwd:
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    je .inh_fwd_h
    cmp dword [rsp + VAL_TYPE], JVT_NODE
    jne .inh_fwd_no
    mov rdi, rbx
    mov esi, [rsp + VAL_DATA]
    mov rdx, [rsp + 96 + 48]
    mov rcx, [rsp + 96 + 56]
    lea r8, [rsp + 72]
    call es_dom_get_prop
    add rsp, 96
    jmp .set_b
.inh_fwd_h:
    mov r13d, [rsp + VAL_DATA]
    add rsp, 96
    jmp .in_hobj_walk
.inh_fwd_no:
    add rsp, 96
    xor eax, eax
    jmp .set_b
.in_hobj_pfwd:
    mov r13d, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
.in_hobj_get:
    mov rdi, rbx
    mov esi, r13d
    mov rdx, [rsp + 48]
    mov rcx, [rsp + 56]
    lea r8, [rsp + 24]
    call vm_hobj_get_raw
    test eax, eax
    jnz .set_b
    ; If checking `key in window`, also check built-in globals (Symbol, Math, customElements, etc.)!
    cmp r13d, [rbx + VM_WINDOW_OBJ]
    jne .in_hobj_nextp
    mov rdi, rbx
    mov rsi, [rsp + 48]
    mov rdx, [rsp + 56]
    lea rcx, [rsp + 24]
    call vm_resolve_builtin
    xor eax, eax
    cmp dword [rsp + 24 + VAL_TYPE], JVT_NULL
    setne al
    test eax, eax
    jnz .set_b
.in_hobj_nextp:
    dec dword [rsp + 64]
    jz .set_b
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    lea r8, [rsp + 24]
    call vm_hobj_get_raw
    test eax, eax
    jnz .in_hobj_hasp
    ; No explicit __proto__: hop once to Object.prototype (unless already on Object.prototype)
    cmp r13d, [rbx + VM_PROTO_OBJ]
    je .in_hobj_miss
    mov r13d, [rbx + VM_PROTO_OBJ]
    mov dword [rsp + 64], 1
    jmp .in_hobj_walk
.in_hobj_hasp:
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    jne .in_hobj_miss
    mov r13d, [rsp + 24 + VAL_DATA]
    jmp .in_hobj_walk
.in_hobj_miss:
    xor eax, eax
    jmp .set_b
.in_arr:
    mov ecx, [rsp + VAL_DATA]
    cmp ecx, [rbx + VM_ARRS_CAP]
    jae .in_false
    shl rcx, 5
    ; Check "length"
    mov rdi, [rsp + 48]
    mov rsi, [rsp + 56]
    lea rdx, [rel s_length]
    mov r8, rcx
    mov ecx, 6
    push r8
    call str_eq
    pop r8
    test eax, eax
    jnz .set_b
    ; Check array expando object (e.g. Object.assign([], { __wiz_RqMYM: ... }))!
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov esi, [r11 +  r8 + HARR_EXP_OBJ]
    pop r11
    test esi, esi
    js .in_arr_idx
    push r8
    mov rdi, rbx
    mov rdx, [rsp + 8 + 48]
    mov rcx, [rsp + 8 + 56]
    call vm_hobj_has_own
    pop r8
    test eax, eax
    jnz .set_b
.in_arr_idx:
    ; Only match numeric indices if key starts with an ASCII digit (or is JVT_INT)
    cmp dword [r12 + VAL_TYPE], JVT_INT
    je .in_arr_num
    mov rax, [rsp + 56]
    test rax, rax
    jz .in_false
    mov rdx, [rsp + 48]
    movzx eax, byte [rdx]
    cmp al, '0'
    jb .in_false
    cmp al, '9'
    ja .in_false
.in_arr_num:
    push r8
    mov rdi, r12
    call val_to_int
    pop r8
    cmp rax, 0
    jl .in_false
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    cmp eax, [r11 +  r8 + HARR_LEN]
    pop r11
    setb al
    movzx eax, al
    jmp .set_b
.in_node:
    mov rdi, rbx
    mov esi, [rsp + VAL_DATA]
    mov rdx, [rsp + 48]
    mov rcx, [rsp + 56]
    lea r8, [rsp + 24]
    call es_dom_get_prop
    jmp .set_b
.in_false:
    xor eax, eax
    jmp .set_b

.op_inst:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_shift
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    xor eax, eax
    ; Built-in constructor checks (Array, Node, Element, HTMLElement, Error, Event, Function, Object)
    cmp dword [rsp + VAL_TYPE], JVT_OBJ
    jne .inst_user
    mov rcx, [rsp + VAL_DATA]
    cmp rcx, OBJ_ARRAY_NS
    je .inst_chk_arr
    cmp rcx, OBJ_OBJECT_NS
    je .inst_chk_obj
    cmp rcx, 50                 ; OBJ_FUNCTION_CTOR
    je .inst_chk_fn
    cmp rcx, 42                 ; OBJ_ERROR_CTOR..OBJ_REFERROR_CTOR (42..46)
    jb .inst_chk_node
    cmp rcx, 46
    jbe .inst_chk_err
.inst_chk_node:
    cmp rcx, 58                 ; OBJ_EVENT_CTOR / OBJ_CUSTOMEV_CTOR
    je .inst_chk_ev
    cmp rcx, 59
    je .inst_chk_ev
    cmp rcx, OBJ_REGEXP_CTOR    ; 27
    je .inst_is_re
    cmp rcx, 51                 ; OBJ_DATE_CTOR
    je .inst_is_date
    cmp rcx, OBJ_FORMDATA_CTOR  ; 30
    je .inst_is_fd
    cmp rcx, 81                 ; OBJ_NODE_CTOR..OBJ_HTMLEL_CTOR (81..83)
    jb .set_b
    cmp rcx, 83
    jbe .inst_is_node
    cmp rcx, 84                 ; OBJ_DOCUMENT_CTOR
    je .inst_is_doc
    cmp rcx, 88                 ; OBJ_DOCFRAG_CTOR
    je .inst_is_frag
    cmp rcx, 89                 ; OBJ_SHADOWROOT_CTOR
    je .inst_is_sr
    jmp .set_b
.inst_is_re:
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .set_b
    mov eax, [r12 + VAL_DATA]
    imul rdx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rdx + HOBJ_FLAGS], OBJF_REGEXP
    setnz al
    movzx eax, al
    jmp .set_b
.inst_is_date:
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .set_b
    mov eax, [r12 + VAL_DATA]
    imul rdx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rdx + HOBJ_FLAGS], 0x80000000 ; OBJF_DATE
    setnz al
    movzx eax, al
    jmp .set_b
.inst_is_fd:
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .set_b
    mov eax, [r12 + VAL_DATA]
    imul rdx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rdx + HOBJ_FLAGS], 0x01000000
    setnz al
    movzx eax, al
    jmp .set_b
.inst_is_node:
    cmp dword [r12 + VAL_TYPE], JVT_NODE
    je .iu_yes
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .in_false
    mov r13d, [rel g_proto_node_base]
    mov eax, [r12 + VAL_DATA]
    jmp .iu_walk_start
.inst_is_doc:
    cmp dword [r12 + VAL_TYPE], JVT_OBJ
    jne .set_b
    cmp qword [r12 + VAL_DATA], OBJ_DOCUMENT
    sete al
    jmp .set_b
.inst_is_frag:
    cmp dword [r12 + VAL_TYPE], JVT_NODE
    je .iif_node
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .in_false
    mov r13d, [rel g_proto_docfrag]
    mov eax, [r12 + VAL_DATA]
    jmp .iu_walk_start
.iif_node:
    mov rax, [rbx + VM_DOC]
    mov r8, [rax + DOC_NODES_PTR]
    movsxd rdx, dword [r12 + VAL_DATA]
    shl rdx, 7
    cmp dword [r8 + rdx + NODE_TYPE], 5 ; NODE_FRAGMENT
    sete al
    jmp .set_b
.inst_is_sr:
    mov r13d, [rel g_proto_shadow]
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    je .iisr_hobj
    cmp dword [r12 + VAL_TYPE], JVT_NODE
    jne .in_false
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    call vm_get_node_expando
    test eax, eax
    js .in_false
    jmp .iu_walk_start
.iisr_hobj:
    mov eax, [r12 + VAL_DATA]
    jmp .iu_walk_start
.inst_chk_arr:
    cmp dword [r12 + VAL_TYPE], JVT_ARR
    sete al
    jmp .set_b
.inst_chk_obj:
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    sete al
    cmp dword [r12 + VAL_TYPE], JVT_ARR
    jne .set_b
    mov eax, 1
    jmp .set_b
.inst_chk_fn:
    cmp dword [r12 + VAL_TYPE], JVT_FN
    je .iu_yes
    cmp dword [r12 + VAL_TYPE], JVT_NATIVE_FN
    sete al
    jmp .set_b
.inst_chk_err:
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .set_b
    mov r8d, [r12 + VAL_DATA]
    imul rdx, r8, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rdx + HOBJ_FLAGS], OBJF_ERROR
    jz .set_b
    cmp rcx, OBJ_ERROR_CTOR
    jne .inst_err_sub
    mov eax, 1
    jmp .set_b
.inst_err_sub:
    push rcx
    sub rsp, 32
    mov rdi, rbx
    mov esi, r8d
    lea rdx, [rel s_constructor]
    mov ecx, 11
    mov r8, rsp
    call vm_hobj_get_raw
    test eax, eax
    jz .ies_no
    cmp dword [rsp + VAL_TYPE], JVT_OBJ
    jne .ies_no
    mov rdx, [rsp + VAL_DATA]
    cmp rdx, [rsp + 32]
    sete al
    movzx eax, al
    jmp .ies_d
.ies_no:
    xor eax, eax
.ies_d:
    add rsp, 40
    jmp .set_b
.inst_chk_ev:
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .set_b
    mov ecx, [r12 + VAL_DATA]
    imul rdx, rcx, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rdx + HOBJ_FLAGS], OBJF_EVENT
    setnz al
    jmp .set_b
.inst_user:
    ; User function or class constructor: walk lhs.__proto__ checking against rhs.prototype
    ; Support both JVT_HOBJ and JVT_NODE (via node expando, e.g. upgraded DocumentFragment/ShadowRoot/Custom Elements!)
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    je .iu_lhs_hobj
    cmp dword [r12 + VAL_TYPE], JVT_NODE
    jne .set_b
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    call vm_get_node_expando
    test eax, eax
    js .in_false
    mov [rsp + 64], eax
    jmp .iu_chk_rhs
.iu_lhs_hobj:
    mov eax, [r12 + VAL_DATA]
    mov [rsp + 64], eax
.iu_chk_rhs:
    mov ecx, [rsp + VAL_TYPE]
    cmp ecx, JVT_FN
    je .iu_fn
    cmp ecx, JVT_HOBJ
    jne .set_b
    mov esi, [rsp + VAL_DATA]
    jmp .iu_getp
.iu_fn:
    mov rdi, rbx
    mov esi, [rsp + VAL_DATA]
    call vm_get_fn_obj
    test eax, eax
    js .in_false
    mov esi, eax
.iu_getp:
    mov rdi, rbx
    lea rdx, [rel s_prototype]
    mov ecx, 9
    lea r8, [rsp + 24]
    call vm_hobj_get_raw
    test eax, eax
    jz .in_false
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    jne .in_false
    mov r13d, [rsp + 24 + VAL_DATA] ; target_proto_id
    mov eax, [rsp + 64]
.iu_walk_start:
    mov ecx, 32
.iu_walk:
    test ecx, ecx
    jz .in_false
    push rcx
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    lea r8, [rsp + 8 + 24]
    call vm_hobj_get_raw
    pop rcx
    test eax, eax
    jz .in_false
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    jne .in_false
    mov eax, [rsp + 24 + VAL_DATA]
    cmp eax, r13d
    je .iu_yes
    dec ecx
    jmp .iu_walk
.iu_yes:
    mov eax, 1
    jmp .set_b

.op:
    mov r13d, eax
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_shift
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop

    ; ECMAScript Abstract Relational Comparison:
    ; 1) If both operands are strings, compare lexicographically by code unit (byte)
    cmp dword [r12 + VAL_TYPE], JVT_STR
    jne .rel_not_both_str
    cmp dword [rsp + VAL_TYPE], JVT_STR
    jne .rel_not_both_str
    mov rsi, [r12 + VAL_DATA]
    mov rdx, [r12 + VAL_LEN]
    mov rdi, [rsp + VAL_DATA]
    mov rcx, [rsp + VAL_LEN]
    mov r8, rdx
    cmp r8, rcx
    jbe .rel_str_min
    mov r8, rcx
.rel_str_min:
    xor r9, r9
.rel_str_loop:
    cmp r9, r8
    jae .rel_str_len
    movzx eax, byte [rsi + r9]
    movzx r10d, byte [rdi + r9]
    cmp eax, r10d
    jne .rel_str_diff
    inc r9
    jmp .rel_str_loop
.rel_str_diff:
    sub rax, r10
    xor ecx, ecx
    jmp .rel_cmp_int
.rel_str_len:
    mov rax, rdx
    sub rax, rcx
    xor ecx, ecx
    jmp .rel_cmp_int
.rel_not_both_str:
    ; undefined (<, <=, >, >=) anything is always false (ToNumber(undefined) = NaN)
    cmp dword [r12 + VAL_TYPE], JVT_NULL
    jne .rel_chk_rhs_undef
    cmp qword [r12 + VAL_DATA], 0
    je .in_false
.rel_chk_rhs_undef:
    cmp dword [rsp + VAL_TYPE], JVT_NULL
    jne .rel_chk_flt
    cmp qword [rsp + VAL_DATA], 0
    je .in_false
.rel_chk_flt:
    cmp dword [r12 + VAL_TYPE], JVT_FLOAT
    je .flt_rel
    cmp dword [rsp + VAL_TYPE], JVT_FLOAT
    je .flt_rel

    mov rdi, r12
    call val_to_int
    push rax
    lea rdi, [rsp + 8]
    call val_to_int
    mov rcx, rax
    pop rax
.rel_cmp_int:
    cmp r13d, TOK_LT
    je .c_lt
    cmp r13d, TOK_LE
    je .c_le
    cmp r13d, TOK_GT
    je .c_gt
    cmp rax, rcx
    setge al
    jmp .set_b
.c_lt:
    cmp rax, rcx
    setl al
    jmp .set_b
.c_le:
    cmp rax, rcx
    setle al
    jmp .set_b
.c_gt:
    cmp rax, rcx
    setg al
    jmp .set_b

.flt_rel:
    mov rdi, r12
    call val_to_f64
    movsd [rsp + 24], xmm0
    mov rdi, rsp
    call val_to_f64
    movsd xmm1, xmm0
    movsd xmm0, [rsp + 24]
    ucomisd xmm0, xmm1
    jp .f_false
    cmp r13d, TOK_LT
    je .f_lt
    cmp r13d, TOK_LE
    je .f_le
    cmp r13d, TOK_GT
    je .f_gt
    ucomisd xmm0, xmm1
    setae al
    jmp .set_b
.f_lt:
    ucomisd xmm0, xmm1
    setb al
    jmp .set_b
.f_le:
    ucomisd xmm0, xmm1
    setbe al
    jmp .set_b
.f_gt:
    ucomisd xmm0, xmm1
    seta al
    jmp .set_b
.f_false:
    xor eax, eax
.set_b:
    movzx eax, al
    mov dword [r12 + VAL_TYPE], JVT_BOOL
    mov [r12 + VAL_DATA], rax
    jmp .loop
.done:
    add rsp, 80
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Equality: ==, != (loose) vs ===, !== (strict: null !== undefined!)
; ============================================================================
js_parse_eq:
    push rbx
    push r12
    push r13
    sub rsp, 48
    mov rbx, rdi
    mov r12, rsi
    call js_parse_rel
.loop:
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_EQ
    je .op
    cmp eax, TOK_NEQ
    je .op
    cmp eax, TOK_SEQ
    je .op
    cmp eax, TOK_SNEQ
    je .op
    jmp .done
.op:
    mov r13d, eax
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_rel
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop

    cmp r13d, TOK_SEQ
    je .do_strict
    cmp r13d, TOK_SNEQ
    je .do_strict
    ; Loose equality: null == undefined is TRUE!
    mov rdi, r12
    mov rsi, rsp
    call vm_val_eq
    cmp r13d, TOK_NEQ
    jne .st_eq
    xor eax, 1
    jmp .st_eq
.do_strict:
    mov rdi, r12
    mov rsi, rsp
    call vm_val_strict_eq
    cmp r13d, TOK_SNEQ
    jne .st_eq
    xor eax, 1
.st_eq:
    mov dword [r12 + VAL_TYPE], JVT_BOOL
    mov [r12 + VAL_DATA], rax
    jmp .loop
.done:
    add rsp, 48
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Bitwise &, ^, |
; ============================================================================
js_parse_bitand:
    push rbx
    push r12
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    call js_parse_eq
.loop:
    cmp dword [rbx + VM_TOK_KIND], TOK_BITAND
    jne .done
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_eq
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    mov rdi, r12
    call val_to_int
    push rax
    lea rdi, [rsp + 8]
    call val_to_int
    pop rcx
    and rax, rcx
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop
.done:
    add rsp, 32
    pop r12
    pop rbx
    ret

js_parse_bitxor:
    push rbx
    push r12
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    call js_parse_bitand
.loop:
    cmp dword [rbx + VM_TOK_KIND], TOK_BITXOR
    jne .done
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_bitand
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    mov rdi, r12
    call val_to_int
    push rax
    lea rdi, [rsp + 8]
    call val_to_int
    pop rcx
    xor rax, rcx
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop
.done:
    add rsp, 32
    pop r12
    pop rbx
    ret

js_parse_bitor:
    push rbx
    push r12
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    call js_parse_bitxor
.loop:
    cmp dword [rbx + VM_TOK_KIND], TOK_BITOR
    jne .done
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_bitxor
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    cmp dword [rbx + VM_SKIPPING], 0
    jne .loop
    mov rdi, r12
    call val_to_int
    push rax
    lea rdi, [rsp + 8]
    call val_to_int
    pop rcx
    or rax, rcx
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .loop
.done:
    add rsp, 32
    pop r12
    pop rbx
    ret

; ============================================================================
; Logical &&, ||, Ternary ? :, Assignment =, +=, -=, *=, /=
; ============================================================================
js_parse_and:
    push rbx
    push r12
    push r13
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    call js_parse_bitor
.loop:
    cmp dword [rbx + VM_TOK_KIND], TOK_AND
    jne .done
    mov rdi, rbx
    call js_lex_next
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov r13d, [rbx + VM_SKIPPING]
    mov rdi, r12
    call val_is_truthy
    test eax, eax
    jnz .eval_rhs
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_bitor
    mov [rbx + VM_SKIPPING], r13d
    jmp .loop
.eval_rhs:
    mov rdi, rbx
    mov rsi, r12
    call js_parse_bitor
    jmp .loop
.done:
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

js_parse_or:
    push rbx
    push r12
    push r13
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    call js_parse_and
.loop:
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_OR
    je .do_or
    cmp eax, TOK_QQ
    je .do_qq
    jmp .done
.do_or:
    mov rdi, rbx
    call js_lex_next
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov r13d, [rbx + VM_SKIPPING]
    mov rdi, r12
    call val_is_truthy
    test eax, eax
    jz .eval_rhs
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_and
    mov [rbx + VM_SKIPPING], r13d
    jmp .loop
.do_qq:
    ; Nullish coalescing `a ?? b`: evaluate RHS only if LHS is null or undefined (JVT_NULL)!
    mov rdi, rbx
    call js_lex_next
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov r13d, [rbx + VM_SKIPPING]
    cmp dword [r12 + VAL_TYPE], JVT_NULL
    je .eval_rhs
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_and
    mov [rbx + VM_SKIPPING], r13d
    jmp .loop
.eval_rhs:
    mov rdi, rbx
    mov rsi, r12
    call js_parse_and
    jmp .loop
.done:
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

js_parse_ternary:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    call js_parse_or
    cmp dword [rbx + VM_TOK_KIND], TOK_QMARK
    jne .done
    mov rdi, rbx
    call js_lex_next
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov r13d, [rbx + VM_SKIPPING]
    mov rdi, r12
    call val_is_truthy
    test eax, eax
    jnz .t_true
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
    mov [rbx + VM_SKIPPING], r13d
    mov rdi, rbx
    mov esi, TOK_COLON
    call js_expect
    mov rdi, rbx
    mov rsi, r12
    call js_parse_assign
    jmp .done
.t_true:
    mov rdi, rbx
    mov rsi, r12
    call js_parse_assign
    mov rdi, rbx
    mov esi, TOK_COLON
    call js_expect
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
    mov [rbx + VM_SKIPPING], r13d
.done:
    add rsp, 32
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

js_parse_assign:
    push rbx
    push r12
    push r13
    sub rsp, 128
    mov rbx, rdi
    mov r12, rsi

    ; ES6 Generator `yield` / `yield*` expression (AssignmentExpression precedence)
    cmp dword [rbx + VM_TOK_KIND], TOK_IDENT
    jne .da_chk_destr
    cmp qword [rbx + VM_TOK_LEN], 5
    jne .da_chk_destr
    cmp dword [rbx + VM_ASYNC_CTX], 0
    jl .da_chk_destr
    mov rax, [rbx + VM_TOK_PTR]
    cmp dword [rax], 0x6c656979 ; "yiel"
    jne .da_chk_destr
    cmp byte [rax + 4], 'd'
    jne .da_chk_destr
    ; Consume 'yield' and optional '*'
    mov rdi, rbx
    call js_lex_next
    xor r13d, r13d              ; is_star = 0
    cmp dword [rbx + VM_TOK_KIND], TOK_STAR
    jne .yd_chk_term
    mov r13d, 1
    mov rdi, rbx
    call js_lex_next
.yd_chk_term:
    ; Bare yield if next token terminates expression (;, ), ], }, ,, :, EOF)
    mov eax, [rbx + VM_TOK_KIND]
    mov dword [rsp + 112], 1    ; has_expr = 1
    cmp eax, TOK_SEMI
    je .yd_no_expr
    cmp eax, TOK_RPAREN
    je .yd_no_expr
    cmp eax, TOK_RBRACK
    je .yd_no_expr
    cmp eax, TOK_RBRACE
    je .yd_no_expr
    cmp eax, TOK_COMMA
    je .yd_no_expr
    cmp eax, TOK_COLON
    je .yd_no_expr
    cmp eax, TOK_EOF
    jne .yd_skip_chk
.yd_no_expr:
    mov dword [rsp + 112], 0
.yd_skip_chk:
    cmp dword [rbx + VM_SKIPPING], 0
    je .yd_exec
    cmp dword [rsp + 112], 0
    je .done
    mov rdi, rbx
    mov rsi, r12
    call js_parse_assign
    jmp .done
.yd_exec:
    mov eax, [rbx + VM_ASYNC_CTX]
    mov [rsp + 116], eax        ; ctx_id
    mov edx, [rbx + VM_ASYNC_STEP]
    mov [rsp + 120], edx        ; step
    inc dword [rbx + VM_ASYNC_STEP]
    imul rcx, rax, HOBJ_SIZE
    mov esi, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2] ; vals_arr_id (low 32)
    mov [rsp + 124], esi
    cmp esi, [rbx + VM_ARRS_CAP]
    jae .yd_fresh
    mov rax, rsi
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov ecx, [r11 + rax + HARR_LEN]
    pop r11
    cmp [rsp + 120], ecx
    jae .yd_fresh
    ; Memoized replay: skip operand without side effects and return vals_arr[step] (or throw if err_arr[step])!
    cmp dword [rsp + 112], 0
    je .yd_rep_load
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
    mov dword [rbx + VM_SKIPPING], 0
.yd_rep_load:
    mov rdi, rbx
    mov esi, [rsp + 124]
    mov edx, [rsp + 120]
    mov rcx, r12
    call vm_harr_get
    ; Check err_arr[step]
    mov rdi, rbx
    mov esi, [rsp + 116]
    lea rdx, [rel s_async_err]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .done
    cmp dword [rsp + VAL_TYPE], JVT_ARR
    jne .done
    mov rdi, rbx
    mov esi, [rsp + VAL_DATA]
    mov edx, [rsp + 120]
    lea rcx, [rsp + 24]
    call vm_harr_get
    cmp dword [rsp + 24 + VAL_TYPE], JVT_INT
    jne .done
    cmp qword [rsp + 24 + VAL_DATA], 0
    je .done
    lea rdi, [rbx + VM_THROW_VAL]
    mov rsi, r12
    call val_copy
    mov dword [rbx + VM_ERROR], 2
    jmp .done
.yd_fresh:
    mov rdi, rsp
    call val_set_null
    cmp dword [rsp + 112], 0
    je .yd_got_val
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
.yd_got_val:
    test r13d, r13d
    jnz .yd_star
    ; Plain `yield expr`: store yielded value on ctx["_y"] and suspend!
    mov rdi, rbx
    mov esi, [rsp + 116]
    lea rdx, [rel s_gen_y]
    mov ecx, 2
    mov r8, rsp
    call vm_hobj_set
    mov dword [rbx + VM_ASYNC_SUSP], 1
    jmp .done
.yd_star:
    ; `yield* iterable`: resolve iterator into [rsp+24..47], call .next() -> [rsp+72..95]
    lea rdi, [rsp + 24]
    mov rsi, rsp
    call val_copy
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    je .yds_hobj
    cmp dword [rsp + VAL_TYPE], JVT_ARR
    jne .yds_done_undef
    mov rdi, rbx
    mov esi, [rbx + VM_PROTO_ARR]
    lea rdx, [rel s_sym_iter_vm]
    mov ecx, 23
    lea r8, [rsp + 48]
    call vm_hobj_get
    test eax, eax
    jz .yds_done_undef
    mov rdi, rbx
    lea rsi, [rsp + 48]
    mov rdx, rsp
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 24]
    call js_call_val
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    jmp .yds_get_next
.yds_hobj:
    mov rdi, rbx
    mov esi, [rsp + VAL_DATA]
    lea rdx, [rel s_sym_iter_vm]
    mov ecx, 23
    lea r8, [rsp + 48]
    call vm_hobj_get
    test eax, eax
    jz .yds_get_next
    mov eax, [rsp + 48 + VAL_TYPE]
    cmp eax, JVT_FN
    je .yds_call_si
    cmp eax, JVT_NATIVE_FN
    jne .yds_get_next
.yds_call_si:
    mov rdi, rbx
    lea rsi, [rsp + 48]
    mov rdx, rsp
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 24]
    call js_call_val
    cmp dword [rbx + VM_ERROR], 0
    jne .done
.yds_get_next:
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    jne .yds_done_undef
    mov rdi, rbx
    mov esi, [rsp + 24 + VAL_DATA]
    lea rdx, [rel s_next_vm]
    mov ecx, 4
    lea r8, [rsp + 48]
    call vm_hobj_get
    test eax, eax
    jz .yds_done_undef
    mov rdi, rbx
    lea rsi, [rsp + 48]
    lea rdx, [rsp + 24]         ; this = sub
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 72]          ; res = {value, done}
    call js_call_val
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rsp + 72 + VAL_TYPE], JVT_HOBJ
    jne .yds_done_undef
    lea rdi, [rsp + 48]
    call val_set_null
    mov rdi, rbx
    mov esi, [rsp + 72 + VAL_DATA]
    lea rdx, [rel s_value_vm]
    mov ecx, 5
    lea r8, [rsp + 48]          ; [rsp+48] = res.value
    call vm_hobj_get
    lea rdi, [rsp]
    call val_set_null
    mov rdi, rbx
    mov esi, [rsp + 72 + VAL_DATA]
    lea rdx, [rel s_done_vm]
    mov ecx, 4
    mov r8, rsp                 ; [rsp] = res.done
    call vm_hobj_get
    mov rdi, rsp
    call val_is_truthy
    test eax, eax
    jnz .yds_imm_done
    ; Delegated iterator yielded! Save ctx["_sub"]=sub, ctx["_y"]=res.value, suspend!
    mov rdi, rbx
    mov esi, [rsp + 116]
    lea rdx, [rel s_gen_sub]
    mov ecx, 4
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov rdi, rbx
    mov esi, [rsp + 116]
    lea rdx, [rel s_gen_y]
    mov ecx, 2
    lea r8, [rsp + 48]
    call vm_hobj_set
    mov dword [rbx + VM_ASYNC_SUSP], 1
    jmp .done
.yds_done_undef:
    lea rdi, [rsp + 48]
    call val_set_null
.yds_imm_done:
    ; Sub-iterator finished immediately: memoize res.value into vals_arr/err_arr & continue!
    mov rdi, rbx
    mov esi, [rsp + 124]
    lea rdx, [rsp + 48]
    call vm_harr_push
    mov rdi, rbx
    mov esi, [rsp + 116]
    lea rdx, [rel s_async_err]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .yds_ret_v
    cmp dword [rsp + VAL_TYPE], JVT_ARR
    jne .yds_ret_v
    mov esi, [rsp + VAL_DATA]
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov qword [rsp + VAL_DATA], 0
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov rdx, rsp
    call vm_harr_push
.yds_ret_v:
    mov rdi, r12
    lea rsi, [rsp + 48]
    call val_copy
    jmp .done

.da_chk_destr:
    ; Expression-level destructuring assignment: ({a: b = 1} = obj) or ([a, b] = arr)!
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_LBRACE
    je .da_try_obj
    cmp eax, TOK_LBRACK
    jne .da_norm
    ; Scan balanced '[...]'
    mov r8, [rbx + VM_SRC]
    mov r9, [rbx + VM_SRC_LEN]
    mov r10, [rbx + VM_POS]
    mov ecx, 1
.da_bl:
    cmp r10, r9
    jae .da_norm
    movzx edx, byte [r8 + r10]
    cmp dl, '"'
    je .da_bstr
    cmp dl, "'"
    je .da_bstr
    cmp dl, '['
    jne .da_bc
    inc ecx
    jmp .da_bn
.da_bc:
    cmp dl, ']'
    jne .da_bn
    dec ecx
    jz .da_bmatch
    jmp .da_bn
.da_bstr:
    inc r10
.da_bsl:
    cmp r10, r9
    jae .da_norm
    cmp byte [r8 + r10], '\'
    jne .da_bse
    add r10, 2
    jmp .da_bsl
.da_bse:
    cmp byte [r8 + r10], dl
    je .da_bn
    inc r10
    jmp .da_bsl
.da_bn:
    inc r10
    jmp .da_bl
.da_bmatch:
    inc r10
    jmp .da_chk_eq
.da_try_obj:
    mov rdi, rbx
    call vm_scan_brace
    test rax, rax
    js .da_norm
    lea r10, [rax + 1]
    mov r8, [rbx + VM_SRC]
    mov r9, [rbx + VM_SRC_LEN]
.da_chk_eq:
    cmp r10, r9
    jae .da_norm
    cmp byte [r8 + r10], ' '
    ja .da_eq_c
    inc r10
    jmp .da_chk_eq
.da_eq_c:
    cmp byte [r8 + r10], '='
    jne .da_norm
    lea r11, [r10 + 1]
    cmp r11, r9
    jae .da_go
    cmp byte [r8 + r11], '='
    je .da_norm
    cmp byte [r8 + r11], '>'
    je .da_norm
.da_go:
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 80], eax         ; pat_tok
    mov rax, [rbx + VM_POS]
    mov [rsp + 88], rax         ; pat_pos
    lea rax, [r10 + 1]
    mov [rbx + VM_POS], rax
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, r12                ; evaluate RHS into out_val
    call js_parse_assign
    ; Save post-RHS lexer state
    mov rax, [rbx + VM_POS]
    mov [rsp + 96], rax
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 104], eax
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 112], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 120], rax
    mov r13, [rbx + VM_TOK_INT]
    ; Rewind to pattern and bind in assign mode (2)
    mov rax, [rsp + 88]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 80]
    mov [rbx + VM_TOK_KIND], eax
    mov rdi, rbx
    mov rsi, r12
    mov edx, 2
    call js_bind_pattern
    ; Restore post-RHS lexer state
    mov rax, [rsp + 96]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 104]
    mov [rbx + VM_TOK_KIND], eax
    mov rax, [rsp + 112]
    mov [rbx + VM_TOK_PTR], rax
    mov rax, [rsp + 120]
    mov [rbx + VM_TOK_LEN], rax
    mov [rbx + VM_TOK_INT], r13
    jmp .done

.da_norm:
    call js_parse_ternary

    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_ASSIGN
    je .is_ass
    cmp eax, TOK_PLUSEQ
    je .is_ass
    cmp eax, TOK_MINUSEQ
    je .is_ass
    cmp eax, TOK_STAREQ
    je .is_ass
    cmp eax, TOK_SLASHEQ
    je .is_ass
    cmp eax, TOK_MODEQ
    je .is_ass
    cmp eax, TOK_ANDEQ
    je .is_ass
    cmp eax, TOK_OREQ
    je .is_ass
    cmp eax, TOK_XOREQ
    je .is_ass
    cmp eax, TOK_SHLEQ
    je .is_ass
    cmp eax, TOK_SAREQ
    je .is_ass
    cmp eax, TOK_SHREQ
    je .is_ass
    cmp eax, TOK_POWEQ
    je .is_ass
    cmp eax, TOK_LAND_EQ
    je .is_ass
    cmp eax, TOK_LOR_EQ
    je .is_ass
    cmp eax, TOK_QQ_EQ
    je .is_ass
    jmp .done

.is_ass:
    mov r13d, eax
    mov rdi, rsp
    lea rsi, [rbx + VM_LAST_LV]
    call val_copy

    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    lea rsi, [rsp + 24]
    call js_parse_assign
    cmp dword [rbx + VM_SKIPPING], 0
    jne .done
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done

    cmp r13d, TOK_ASSIGN
    je .plain_assign
    cmp r13d, TOK_PLUSEQ
    je .pluseq
    cmp r13d, TOK_LAND_EQ
    je .land_eq
    cmp r13d, TOK_LOR_EQ
    je .lor_eq
    cmp r13d, TOK_QQ_EQ
    je .qq_eq
    cmp r13d, TOK_MODEQ
    jae .ext_compound
    ; Float check for -=, *=, /=
    cmp dword [r12 + VAL_TYPE], JVT_FLOAT
    je .c_flt
    cmp dword [rsp + 24 + VAL_TYPE], JVT_FLOAT
    je .c_flt
    mov rdi, r12
    call val_to_int
    push rax
    lea rdi, [rsp + 24 + 8]
    call val_to_int
    mov rcx, rax
    pop rax
    cmp r13d, TOK_MINUSEQ
    je .c_sub
    cmp r13d, TOK_STAREQ
    je .c_mul
    test rcx, rcx
    jz .c_div0
    mov r8, rax
    cqo
    idiv rcx
    test rdx, rdx
    jz .c_store_int
    cvtsi2sd xmm0, r8
    cvtsi2sd xmm1, rcx
    divsd xmm0, xmm1
    mov dword [r12 + VAL_TYPE], JVT_FLOAT
    movsd [r12 + VAL_DATA], xmm0
    jmp .do_store
.land_eq:
    mov rdi, r12
    call val_is_truthy
    test eax, eax
    jz .done
    jmp .plain_assign
.lor_eq:
    mov rdi, r12
    call val_is_truthy
    test eax, eax
    jnz .done
    jmp .plain_assign
.qq_eq:
    cmp dword [r12 + VAL_TYPE], JVT_NULL
    jne .done
    jmp .plain_assign
.ext_compound:
    mov rdi, r12
    call val_to_int
    push rax
    lea rdi, [rsp + 24 + 8]
    call val_to_int
    mov rcx, rax
    pop rax
    cmp r13d, TOK_ANDEQ
    je .ec_and
    cmp r13d, TOK_OREQ
    je .ec_or
    cmp r13d, TOK_XOREQ
    je .ec_xor
    cmp r13d, TOK_SHLEQ
    je .ec_shl
    cmp r13d, TOK_SAREQ
    je .ec_sar
    cmp r13d, TOK_SHREQ
    je .ec_shr
    cmp r13d, TOK_MODEQ
    je .ec_mod
    ; TOK_POWEQ
    mov r8, rax
    mov rax, 1
.ec_pl:
    test rcx, rcx
    jle .c_store_int
    imul rax, r8
    dec rcx
    jmp .ec_pl
.ec_and: and rax, rcx
         jmp .c_store_int
.ec_or:  or rax, rcx
         jmp .c_store_int
.ec_xor: xor rax, rcx
         jmp .c_store_int
.ec_shl: shl rax, cl
         jmp .c_store_int
.ec_sar: sar rax, cl
         jmp .c_store_int
.ec_shr: shr eax, cl
         jmp .c_store_int
.ec_mod: test rcx, rcx
         jz .c_div0
         cqo
         idiv rcx
         mov rax, rdx
         jmp .c_store_int
.c_div0:
    xor eax, eax
    jmp .c_store_int
.c_sub:
    sub rax, rcx
    jmp .c_store_int
.c_mul:
    imul rax, rcx
.c_store_int:
    mov dword [r12 + VAL_TYPE], JVT_INT
    mov [r12 + VAL_DATA], rax
    jmp .do_store

.pluseq:
    cmp dword [r12 + VAL_TYPE], JVT_STR
    je .pe_str
    cmp dword [rsp + 24 + VAL_TYPE], JVT_STR
    je .pe_str
    cmp dword [r12 + VAL_TYPE], JVT_FLOAT
    je .c_flt
    cmp dword [rsp + 24 + VAL_TYPE], JVT_FLOAT
    je .c_flt
    mov rdi, r12
    call val_to_int
    push rax
    lea rdi, [rsp + 24 + 8]
    call val_to_int
    pop rcx
    add rax, rcx
    jmp .c_store_int

.c_flt:
    mov rdi, r12
    call val_to_f64
    movsd [rsp + 48], xmm0
    lea rdi, [rsp + 24]
    call val_to_f64
    movsd xmm1, xmm0
    movsd xmm0, [rsp + 48]
    cmp r13d, TOK_PLUSEQ
    je .cf_add
    cmp r13d, TOK_MINUSEQ
    je .cf_sub
    cmp r13d, TOK_STAREQ
    je .cf_mul
    divsd xmm0, xmm1
    jmp .cf_st
.cf_add: addsd xmm0, xmm1
         jmp .cf_st
.cf_sub: subsd xmm0, xmm1
         jmp .cf_st
.cf_mul: mulsd xmm0, xmm1
.cf_st:
    mov dword [r12 + VAL_TYPE], JVT_FLOAT
    movsd [r12 + VAL_DATA], xmm0
    jmp .do_store

.pe_str:
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rsp + 48]         ; lhs_ptr
    lea rcx, [rsp + 56]         ; lhs_len
    call val_to_str
    mov rdi, rbx
    lea rsi, [rsp + 24]
    lea rdx, [rsp + 64]         ; rhs_ptr
    lea rcx, [rsp + 72]         ; rhs_len
    call val_to_str
    mov r8, [rsp + 48]          ; lhs_ptr
    mov r9, [rsp + 56]          ; lhs_len
    mov r10, [rsp + 72]         ; rhs_len
    lea r11, [r9 + r10]         ; new_len
    ; Fast O(1) geometric in-place append for `w += ch` accumulator loops (avoids O(N^2) arena blowup!)
    cmp r8, [rel g_last_cat_ptr]
    jne .pe_str_alloc
    cmp r9, [rel g_last_cat_len]
    jne .pe_str_alloc
    lea rax, [r11 + 1]
    cmp rax, [rel g_last_cat_cap]
    ja .pe_str_alloc
    ; Fits in existing geometric buffer! Just append rhs bytes at lhs_ptr + lhs_len!
    push r8
    push r11
    lea rdi, [r8 + r9]
    mov rsi, [rsp + 16 + 64]
    mov rdx, r10
    call mem_copy
    pop rcx                     ; new_len
    pop rax                     ; lhs_ptr
    mov byte [rax + rcx], 0
    mov [rel g_last_cat_len], rcx
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov [r12 + VAL_DATA], rax
    mov [r12 + VAL_LEN], rcx
    jmp .do_store
.pe_str_alloc:
    lea rsi, [r11 + 1]          ; min_cap = new_len + 1
    cmp r9, 16
    jb .pe_str_cap_ok
    lea rax, [r9 * 2 + 16]      ; 2x geometric growth for growing strings
    add rax, r10
    cmp rax, rsi
    jbe .pe_str_cap_ok
    mov rsi, rax
.pe_str_cap_ok:
    push rsi                    ; save alloc_cap
    mov rdi, rbx
    call vm_arena_alloc
    pop rcx                     ; alloc_cap
    test rax, rax
    jz .done
    mov [rel g_last_cat_ptr], rax
    mov [rel g_last_cat_cap], rcx
    push rax
    mov rdi, rax
    mov rsi, [rsp + 48 + 8]
    mov rdx, [rsp + 56 + 8]
    call mem_copy
    mov rdi, [rsp]
    add rdi, [rsp + 56 + 8]
    mov rsi, [rsp + 64 + 8]
    mov rdx, [rsp + 72 + 8]
    call mem_copy
    pop rax
    mov rcx, [rsp + 56]
    add rcx, [rsp + 72]
    mov byte [rax + rcx], 0
    mov [rel g_last_cat_len], rcx
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov [r12 + VAL_DATA], rax
    mov [r12 + VAL_LEN], rcx
    jmp .do_store

.plain_assign:
    mov rdi, r12
    lea rsi, [rsp + 24]
    call val_copy

.do_store:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    call js_lval_store
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE

.done:
    add rsp, 128
    pop r13
    pop r12
    pop rbx
    ret

; Comma operator: expr1, expr2, ... (CRITICAL for minified Preact, React 18, htmx!)
js_parse_expr:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    call js_parse_assign
.comma_loop:
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
    cmp dword [rbx + VM_TOK_KIND], TOK_COMMA
    jne .done
    mov rdi, rbx
    call js_lex_next
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov rdi, rbx
    mov rsi, r12
    call js_parse_assign
    jmp .comma_loop
.done:
    pop r12
    pop rbx
    ret

; ============================================================================
; Recursive Destructuring Binder: js_bind_pattern(rdi=vm, rsi=val_ptr, edx=decl_mode)
; decl_mode: 0=let/const (vm_decl_var), 1=var (vm_decl_var_fn), 2=assign (vm_set_var)
; Handles `{ a, b: c = 1, ...rest }` and `[x, y = 2, ...rest]`!
; ============================================================================
js_bind_pattern:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 128                ; [rsp..23]=elem_val, [rsp+24..47]=tmp, [rsp+48]=kp, [rsp+56]=kl, [rsp+64]=idx, [rsp+72]=used_arr, [rsp+96..119]=saved_lv
    mov rbx, rdi
    mov r12, rsi                ; rhs val_ptr
    mov r13d, edx               ; decl_mode

    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_LBRACE
    je .bp_obj
    cmp eax, TOK_LBRACK
    je .bp_arr
    cmp eax, TOK_IDENT
    jne .done
    mov r14, [rbx + VM_TOK_PTR]
    mov r15, [rbx + VM_TOK_LEN]
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_SKIPPING], 0
    jne .done
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    mov rcx, r12
    call .store_id
    jmp .done

.bp_obj:
    mov rdi, rbx
    call js_lex_next            ; consume '{'
    ; Track consumed keys in a small temp array if needed for ...rest
    mov dword [rsp + 72], -1
    cmp dword [rbx + VM_SKIPPING], 0
    jne .bpo_l
    cmp dword [r12 + VAL_TYPE], JVT_NULL
    jne .bpo_ok
    mov rdi, rbx
    mov esi, OBJ_TYPEERROR_CTOR
    lea rdx, [rel s_err_null_obj_vm]
    mov ecx, 42
    call es_throw_err
    jmp .done
.bpo_ok:
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 72], eax
.bpo_l:
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_RBRACE
    je .bpo_end
    cmp eax, TOK_EOF
    je .done
    ; Rest property: ...rest
    cmp eax, TOK_DOTDOTDOT
    je .bpo_rest
    ; Computed property key in object destructuring: { [expr]: target }
    cmp eax, TOK_LBRACK
    jne .bpo_norm_key
    mov rdi, rbx
    call js_lex_next            ; consume '['
    mov rdi, rbx
    lea rsi, [rsp + 24]
    call js_parse_assign
    mov rdi, rbx
    mov esi, TOK_RBRACK
    call js_expect
    test eax, eax
    jz .done
    mov qword [rsp + 48], 0
    mov qword [rsp + 56], 0
    cmp dword [rbx + VM_SKIPPING], 0
    jne .bpo_rec_key
    mov rdi, rbx
    lea rsi, [rsp + 24]
    lea rdx, [rsp + 48]
    lea rcx, [rsp + 56]
    call val_to_str
    mov r14, [rsp + 48]
    mov r15, [rsp + 56]
    jmp .bpo_rec_key
.bpo_norm_key:
    ; Property key (ident, str, or keyword)
    mov r14, [rbx + VM_TOK_PTR] ; key_ptr
    mov r15, [rbx + VM_TOK_LEN] ; key_len
    mov [rsp + 48], r14
    mov [rsp + 56], r15
    mov rdi, rbx
    call js_lex_next
.bpo_rec_key:
    ; Record key as consumed
    cmp dword [rsp + 72], 0
    jl .bpo_fetch
    mov dword [rsp + 24 + VAL_TYPE], JVT_STR
    mov [rsp + 24 + VAL_DATA], r14
    mov [rsp + 24 + VAL_LEN], r15
    mov rdi, rbx
    mov esi, [rsp + 72]
    lea rdx, [rsp + 24]
    call vm_harr_push
.bpo_fetch:
    mov rdi, rsp
    call val_set_null
    cmp dword [rbx + VM_SKIPPING], 0
    jne .bpo_target
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .bpo_target
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    mov rdx, [rsp + 48]
    mov rcx, [rsp + 56]
    mov r8, rsp
    call vm_hobj_get
.bpo_target:
    cmp dword [rbx + VM_TOK_KIND], TOK_COLON
    jne .bpo_shorthand
    mov rdi, rbx
    call js_lex_next            ; consume ':'
    ; Target may be nested pattern or ident with optional `= default`
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_LBRACE
    je .bpo_nest
    cmp eax, TOK_LBRACK
    je .bpo_nest
    cmp r13d, 2
    je .bpo_lval
    cmp eax, TOK_IDENT
    jne .bp_err
    mov r14, [rbx + VM_TOK_PTR]
    mov r15, [rbx + VM_TOK_LEN]
    mov rdi, rbx
    call js_lex_next
    jmp .bpo_def
.bpo_lval:
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov rdi, rbx
    lea rsi, [rsp + 24]
    call js_parse_postfix
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    lea rdi, [rsp + 96]
    lea rsi, [rbx + VM_LAST_LV]
    mov edx, LV_SIZE
    call mem_copy
    cmp dword [rbx + VM_TOK_KIND], TOK_ASSIGN
    jne .bpo_lval_st
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_SKIPPING], 0
    jne .bpo_lv_sk
    cmp dword [rsp + VAL_TYPE], JVT_NULL
    jne .bpo_lv_sk
    cmp qword [rsp + VAL_DATA], 0
    jne .bpo_lv_sk
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
    jmp .bpo_lval_st
.bpo_lv_sk:
    push r13
    mov r13d, [rbx + VM_SKIPPING]
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    lea rsi, [rsp + 8 + 24]
    call js_parse_assign
    mov [rbx + VM_SKIPPING], r13d
    pop r13
.bpo_lval_st:
    cmp dword [rbx + VM_SKIPPING], 0
    jne .bpo_comma
    mov rdi, rbx
    lea rsi, [rsp + 96]
    mov rdx, rsp
    call js_lval_store
    jmp .bpo_comma
.bpo_nest:
    mov rdi, rbx
    mov rsi, rsp
    mov edx, r13d
    call js_bind_pattern
    jmp .bpo_comma
.bpo_shorthand:
    mov r14, [rsp + 48]
    mov r15, [rsp + 56]
.bpo_def:
    cmp dword [rbx + VM_TOK_KIND], TOK_ASSIGN
    jne .bpo_store
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_SKIPPING], 0
    jne .bpo_skip_d
    cmp dword [rsp + VAL_TYPE], JVT_NULL
    jne .bpo_skip_d
    cmp qword [rsp + VAL_DATA], 0
    jne .bpo_skip_d
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
    jmp .bpo_store
.bpo_skip_d:
    push r13
    mov r13d, [rbx + VM_SKIPPING]
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    lea rsi, [rsp + 8 + 24]
    call js_parse_assign
    mov [rbx + VM_SKIPPING], r13d
    pop r13
.bpo_store:
    cmp dword [rbx + VM_SKIPPING], 0
    jne .bpo_comma
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    mov rcx, rsp
    call .store_id
.bpo_comma:
    cmp dword [rbx + VM_TOK_KIND], TOK_COMMA
    je .bpo_cnext
    cmp dword [rbx + VM_TOK_KIND], TOK_RBRACE
    je .bpo_end
    jmp .bp_err
.bpo_cnext:
    mov rdi, rbx
    call js_lex_next
    jmp .bpo_l
.bpo_rest:
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], TOK_IDENT
    jne .bp_err
    mov r14, [rbx + VM_TOK_PTR]
    mov r15, [rbx + VM_TOK_LEN]
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_SKIPPING], 0
    jne .bpo_comma
    mov rdi, rbx
    call vm_hobj_new
    mov [rsp + 80], eax
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], rax
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .bpo_r_st
    mov eax, [r12 + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    lea r8, [rbx + VM_OBJS_OFF + rcx]
    xor ecx, ecx
.bpor_l:
    cmp ecx, [r8 + HOBJ_PROP_COUNT]
    jae .bpo_r_st
    imul rax, rcx, PROP_SIZE
    push rcx
    push r8
    push rax
    ; Check if key already consumed in [rsp+72]
    mov rdi, [r8 + HOBJ_PROPS_PTR]
    mov r9, [rdi + rax + PROP_KEY_PTR]
    mov r10, [rdi + rax + PROP_KEY_LEN]
    mov edx, [rsp + 24 + 72]
    shl rdx, 5
    push r10
    mov r10, [rbx + VM_ARRS_PTR]
    mov r11d, [r10 +  rdx + HARR_LEN]
    pop r10
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov rdx, [r11 +  rdx + HARR_DATA]
    pop r11
    xor esi, esi
.bpor_chk:
    cmp esi, r11d
    jae .bpor_cp
    imul rdi, rsi, VAL_SIZE
    cmp [rdx + rdi + VAL_LEN], r10
    jne .bpor_cn
    push rsi
    push rdx
    push r9
    push r10
    push r11
    mov rdi, [rdx + rdi + VAL_DATA]
    mov rsi, r10
    mov rdx, r9
    mov rcx, r10
    call str_eq
    pop r11
    pop r10
    pop r9
    pop rdx
    pop rsi
    test eax, eax
    jnz .bpor_skip
.bpor_cn:
    inc esi
    jmp .bpor_chk
.bpor_cp:
    pop rax
    pop r8
    push r8
    push rax
    mov r10, [r8 + HOBJ_PROPS_PTR]
    mov rdi, rbx
    mov esi, [rsp + 24 + 80]
    mov rdx, [r10 + rax + PROP_KEY_PTR]
    mov rcx, [r10 + rax + PROP_KEY_LEN]
    lea r8, [r10 + rax + PROP_VAL]
    call vm_hobj_set
.bpor_skip:
    pop rax
    pop r8
    pop rcx
    inc ecx
    jmp .bpor_l
.bpo_r_st:
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    mov rcx, rsp
    call .store_id
    jmp .bpo_comma
.bpo_end:
    mov rdi, rbx
    call js_lex_next
    jmp .done

.bp_arr:
    mov rdi, rbx
    call js_lex_next            ; consume '['
    mov qword [rsp + 64], 0     ; idx = 0
.bpa_l:
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_RBRACK
    je .bpa_end
    cmp eax, TOK_EOF
    je .done
    ; Elided hole: [, b]
    cmp eax, TOK_COMMA
    jne .bpa_chk_rest
    inc qword [rsp + 64]
    mov rdi, rbx
    call js_lex_next
    jmp .bpa_l
.bpa_chk_rest:
    cmp eax, TOK_DOTDOTDOT
    je .bpa_rest
    ; Fetch element at [rsp+64]
    mov rdi, rsp
    call val_set_null
    cmp dword [rbx + VM_SKIPPING], 0
    jne .bpa_bind
    cmp dword [r12 + VAL_TYPE], JVT_ARR
    jne .bpa_bind
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    mov rdx, [rsp + 64]
    mov rcx, rsp
    call vm_harr_get
.bpa_bind:
    inc qword [rsp + 64]
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_LBRACE
    je .bpa_nest
    cmp eax, TOK_LBRACK
    je .bpa_nest
    cmp r13d, 2
    je .bpa_lval
    cmp eax, TOK_IDENT
    jne .bp_err
    mov r14, [rbx + VM_TOK_PTR]
    mov r15, [rbx + VM_TOK_LEN]
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], TOK_ASSIGN
    jne .bpa_store
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_SKIPPING], 0
    jne .bpa_skip_d
    cmp dword [rsp + VAL_TYPE], JVT_NULL
    jne .bpa_skip_d
    cmp qword [rsp + VAL_DATA], 0
    jne .bpa_skip_d
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
    jmp .bpa_store
.bpa_skip_d:
    push r13
    mov r13d, [rbx + VM_SKIPPING]
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    lea rsi, [rsp + 8 + 24]
    call js_parse_assign
    mov [rbx + VM_SKIPPING], r13d
    pop r13
.bpa_store:
    cmp dword [rbx + VM_SKIPPING], 0
    jne .bpa_comma
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    mov rcx, rsp
    call .store_id
    jmp .bpa_comma
.bpa_lval:
    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_NONE
    mov rdi, rbx
    lea rsi, [rsp + 24]
    call js_parse_postfix
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    lea rdi, [rsp + 96]
    lea rsi, [rbx + VM_LAST_LV]
    mov edx, LV_SIZE
    call mem_copy
    cmp dword [rbx + VM_TOK_KIND], TOK_ASSIGN
    jne .bpa_lval_st
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_SKIPPING], 0
    jne .bpa_lv_sk
    cmp dword [rsp + VAL_TYPE], JVT_NULL
    jne .bpa_lv_sk
    cmp qword [rsp + VAL_DATA], 0
    jne .bpa_lv_sk
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
    jmp .bpa_lval_st
.bpa_lv_sk:
    push r13
    mov r13d, [rbx + VM_SKIPPING]
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    lea rsi, [rsp + 8 + 24]
    call js_parse_assign
    mov [rbx + VM_SKIPPING], r13d
    pop r13
.bpa_lval_st:
    cmp dword [rbx + VM_SKIPPING], 0
    jne .bpa_comma
    mov rdi, rbx
    lea rsi, [rsp + 96]
    mov rdx, rsp
    call js_lval_store
    jmp .bpa_comma
.bpa_nest:
    mov rdi, rbx
    mov rsi, rsp
    mov edx, r13d
    call js_bind_pattern
.bpa_comma:
    cmp dword [rbx + VM_TOK_KIND], TOK_COMMA
    je .bpa_cnext
    cmp dword [rbx + VM_TOK_KIND], TOK_RBRACK
    je .bpa_end
    jmp .bp_err
.bpa_cnext:
    mov rdi, rbx
    call js_lex_next
    jmp .bpa_l
.bpa_rest:
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], TOK_IDENT
    jne .bp_err
    mov r14, [rbx + VM_TOK_PTR]
    mov r15, [rbx + VM_TOK_LEN]
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_SKIPPING], 0
    jne .bpa_comma
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 80], eax
    mov dword [rsp + VAL_TYPE], JVT_ARR
    mov [rsp + VAL_DATA], rax
    cmp dword [r12 + VAL_TYPE], JVT_ARR
    jne .bpa_rst
    mov eax, [r12 + VAL_DATA]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r8d, [r11 +  rax + HARR_LEN]
    pop r11
    mov rcx, [rsp + 64]
.bpar_l:
    cmp ecx, r8d
    jae .bpa_rst
    push rcx
    push r8
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    mov edx, ecx
    lea rcx, [rsp + 16 + 24]
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 16 + 80]
    lea rdx, [rsp + 16 + 24]
    call vm_harr_push
    pop r8
    pop rcx
    inc ecx
    jmp .bpar_l
.bpa_rst:
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    mov rcx, rsp
    call .store_id
    jmp .bpa_comma
.bpa_end:
    mov rdi, rbx
    call js_lex_next
    jmp .done
.bp_err:
    mov rdi, rbx
    lea rsi, [rel err_syntax]
    call vm_set_error
    jmp .done

.done:
    add rsp, 128
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

.store_id:
    cmp r13d, 0
    je vm_decl_var
    cmp r13d, 1
    je vm_decl_var_fn
    jmp vm_set_var

; ============================================================================
; Statement Parser: js_parse_stmt(rdi=vm)
; Supports lexical block scoping, destructuring, switch/case/default,
; do...while, for...in, for...of, labeled statements, try/catch/finally!
; ============================================================================
js_parse_stmt:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=val, [rsp+24..143]=loop/try/switch/for-in-of saved state
    sub rsp, 160
    mov rbx, rdi

    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rbx + VM_SKIPPING], 0
    jne .s_dispatch
    cmp dword [rbx + VM_RETURNING], 0
    jne .done
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
    cmp dword [rbx + VM_BREAK_FLAG], 0
    jne .done
.s_dispatch:

    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_EOF
    je .done
    cmp eax, TOK_SEMI
    je .s_empty
    cmp eax, TOK_LBRACE
    je .s_block
    cmp eax, KW_LET
    je .s_let
    cmp eax, KW_CONST
    je .s_let
    cmp eax, KW_VAR
    je .s_var
    cmp eax, KW_IF
    je .s_if
    cmp eax, KW_WHILE
    je .s_while
    cmp eax, KW_DO
    je .s_dowhile
    cmp eax, KW_FOR
    je .s_for
    cmp eax, KW_SWITCH
    je .s_switch
    cmp eax, KW_FUNCTION
    je .s_func
    cmp eax, KW_CLASS
    je .s_class
    cmp eax, KW_ASYNC
    je .s_async
    cmp eax, KW_RETURN
    je .s_return
    cmp eax, KW_TRY
    je .s_try
    cmp eax, KW_THROW
    je .s_throw
    cmp eax, KW_BREAK
    je .s_break
    cmp eax, KW_CONTINUE
    je .s_continue
    cmp eax, KW_UNSUP
    je .s_unsup
    cmp eax, TOK_BAD
    je .s_unsup

    ; Check for labeled statement: `ident : stmt` (used in React 18 & Preact!)
    cmp eax, TOK_IDENT
    jne .s_chk_arr_destr_assign
    ; Peek if next byte after whitespace is ':'
    mov r8, [rbx + VM_SRC]
    mov r9, [rbx + VM_SRC_LEN]
    mov r10, [rbx + VM_POS]
.lbl_ws:
    cmp r10, r9
    jae .s_expr_stmt
    cmp byte [r8 + r10], ' '
    ja .lbl_chk
    inc r10
    jmp .lbl_ws
.lbl_chk:
    cmp byte [r8 + r10], ':'
    jne .s_expr_stmt
    ; Labeled statement! Save label in VM_CUR_LBL_P/L and execute inner stmt
    mov r12, [rbx + VM_TOK_PTR]
    mov r13, [rbx + VM_TOK_LEN]
    mov [rbx + VM_CUR_LBL_P], r12
    mov [rbx + VM_CUR_LBL_L], r13
    mov rdi, rbx
    call js_lex_next            ; consume label ident
    mov rdi, rbx
    call js_lex_next            ; consume ':'
    mov rdi, rbx
    call js_parse_stmt
    ; If labeled break matched THIS label, clear VM_BREAK_FLAG!
    cmp dword [rbx + VM_BREAK_FLAG], 1
    jne .lbl_clr
    cmp qword [rbx + VM_BREAK_LBL_L], 0
    je .lbl_clr
    cmp [rbx + VM_BREAK_LBL_L], r13
    jne .lbl_clr
    mov rdi, [rbx + VM_BREAK_LBL_P]
    mov rsi, r13
    mov rdx, r12
    mov rcx, r13
    call str_eq
    test eax, eax
    jz .lbl_clr
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov qword [rbx + VM_BREAK_LBL_L], 0
.lbl_clr:
    mov qword [rbx + VM_CUR_LBL_L], 0
    jmp .done

.s_chk_arr_destr_assign:
    ; Check array destructuring assignment `[a, b] = expr`
    cmp eax, TOK_LBRACK
    jne .s_expr_stmt
    ; Scan balanced '[...]' to see if immediately followed by '=' (not '==')
    mov r8, [rbx + VM_SRC]
    mov r9, [rbx + VM_SRC_LEN]
    mov r10, [rbx + VM_POS]
    mov ecx, 1
.ada_sc:
    cmp r10, r9
    jae .s_expr_stmt
    mov al, [r8 + r10]
    inc r10
    cmp al, '['
    jne .ada_rb
    inc ecx
    jmp .ada_sc
.ada_rb:
    cmp al, ']'
    jne .ada_sc
    dec ecx
    jnz .ada_sc
.ada_ws:
    cmp r10, r9
    jae .s_expr_stmt
    cmp byte [r8 + r10], ' '
    ja .ada_eq
    inc r10
    jmp .ada_ws
.ada_eq:
    cmp byte [r8 + r10], '='
    jne .s_expr_stmt
    lea r11, [r10 + 1]
    cmp r11, r9
    jae .ada_yes
    cmp byte [r8 + r11], '='
    je .s_expr_stmt
.ada_yes:
    ; Save pattern start, evaluate RHS after '=', then run js_bind_pattern(mode=2)!
    mov rax, [rbx + VM_POS]
    mov [rsp + 24], rax         ; pattern start (after '[')
    inc r10                     ; byte after '='
    mov [rbx + VM_POS], r10
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp                ; RHS value
    call js_parse_assign
    ; Save after-RHS pos/tok
    mov rax, [rbx + VM_POS]
    mov [rsp + 32], rax
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 40], eax
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 48], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 56], rax
    mov rax, [rbx + VM_TOK_INT]
    mov [rsp + 64], rax
    ; Rewind to '[' and bind pattern
    mov rax, [rsp + 24]
    mov [rbx + VM_POS], rax
    mov dword [rbx + VM_TOK_KIND], TOK_LBRACK
    mov rdi, rbx
    mov rsi, rsp
    mov edx, 2                  ; assign mode
    call js_bind_pattern
    ; Restore after-RHS lexer state
    mov rax, [rsp + 32]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 40]
    mov [rbx + VM_TOK_KIND], eax
    mov rax, [rsp + 48]
    mov [rbx + VM_TOK_PTR], rax
    mov rax, [rsp + 56]
    mov [rbx + VM_TOK_LEN], rax
    mov rax, [rsp + 64]
    mov [rbx + VM_TOK_INT], rax
    jmp .opt_semi

.s_expr_stmt:
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_expr
    cmp dword [rbx + VM_SKIPPING], 0
    jne .opt_semi
    lea rdi, [rbx + VM_LAST_VAL]
    mov rsi, rsp
    call val_copy
    jmp .opt_semi

.s_empty:
    mov rdi, rbx
    call js_lex_next
    jmp .done

.s_unsup:
    mov rdi, rbx
    lea rsi, [rel err_syntax]
    call vm_set_error
    jmp .done

.s_block:
    ; Scan matching '}' so labeled break cleanly positions after this block!
    mov qword [rsp + 24], -1
    mov rdi, rbx
    call vm_scan_brace
    test rax, rax
    js .blk_c
    inc rax
    mov [rsp + 24], rax
.blk_c:
    mov rdi, rbx
    call js_lex_next            ; consume '{'
    mov r12d, [rbx + VM_CUR_SCOPE]
    mov r13d, [rbx + VM_SCOPE_DEPTH]
    cmp dword [rbx + VM_SKIPPING], 0
    jne .blk_loop
    mov rdi, rbx
    mov esi, r12d
    xor edx, edx                ; is_fn_scope = 0 (block scope!)
    call vm_scope_new
    mov [rbx + VM_CUR_SCOPE], eax
    inc dword [rbx + VM_SCOPE_DEPTH]
.blk_loop:
    cmp dword [rbx + VM_ERROR], 0
    jne .blk_unwind
    cmp dword [rbx + VM_RETURNING], 0
    jne .blk_unwind
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .blk_unwind
    cmp dword [rbx + VM_BREAK_FLAG], 0
    jne .blk_break_seek
    cmp dword [rbx + VM_TOK_KIND], TOK_RBRACE
    je .blk_end
    cmp dword [rbx + VM_TOK_KIND], TOK_EOF
    je .s_unexp
    push qword [rbx + VM_POS]
    push qword [rbx + VM_TOK_KIND]
    mov rdi, rbx
    call js_parse_stmt
    pop rcx
    pop rax
    cmp dword [rbx + VM_ERROR], 0
    jne .blk_unwind
    cmp dword [rbx + VM_RETURNING], 0
    jne .blk_unwind
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .blk_unwind
    cmp dword [rbx + VM_BREAK_FLAG], 0
    jne .blk_break_seek
    cmp dword [rbx + VM_TOK_KIND], TOK_RBRACE
    je .blk_end
    cmp dword [rbx + VM_TOK_KIND], TOK_EOF
    je .s_unexp
    cmp rax, [rbx + VM_POS]
    jne .blk_loop
    cmp ecx, [rbx + VM_TOK_KIND]
    jne .blk_loop
    mov rdi, rbx
    lea rsi, [rel err_syntax]
    call vm_set_error
    jmp .blk_unwind
.blk_break_seek:
    cmp qword [rsp + 24], 0
    jl .blk_unwind
    mov rax, [rsp + 24]
    mov [rbx + VM_POS], rax
    mov rdi, rbx
    call js_lex_next
    jmp .blk_unwind
.blk_end:
    mov rdi, rbx
    call js_lex_next
.blk_unwind:
    cmp dword [rbx + VM_SKIPPING], 0
    jne .done
    mov [rbx + VM_CUR_SCOPE], r12d
    mov [rbx + VM_SCOPE_DEPTH], r13d
    jmp .done

.s_let:
    mov dword [rsp + 120], 0    ; let/const -> block scope
    jmp .s_var_common
.s_var:
    mov dword [rsp + 120], 1    ; var -> function scope!
.s_var_common:
    mov rdi, rbx
    call js_lex_next
.var_loop:
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_LBRACE
    je .var_destr
    cmp eax, TOK_LBRACK
    je .var_destr
    cmp eax, TOK_IDENT
    jne .s_unexp
    mov r12, [rbx + VM_TOK_PTR]
    mov r13, [rbx + VM_TOK_LEN]
    mov rdi, rbx
    call js_lex_next
    mov rdi, rsp
    call val_set_null
    cmp dword [rbx + VM_TOK_KIND], TOK_ASSIGN
    jne .var_decl
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
.var_decl:
    cmp dword [rbx + VM_SKIPPING], 0
    je .vd_exec
    cmp dword [rsp + 120], 1
    jne .var_more
    ; Hoist `var` in skipped branch (if/else/catch/loop) to enclosing fn scope as undefined!
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    xor ecx, ecx
    call vm_decl_var_fn
    jmp .var_more
.vd_exec:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, rsp
    cmp dword [rsp + 120], 0
    jne .vd_fn
    call vm_decl_var
    jmp .var_more
.vd_fn:
    call vm_decl_var_fn
    jmp .var_more

.var_destr:
    ; Save pattern start token & pos, skip pattern to '=', eval RHS, then rewind & bind!
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 24], eax
    mov rax, [rbx + VM_POS]
    mov [rsp + 32], rax
    ; Skip balanced pattern using VM_SKIPPING=1
    mov r14d, [rbx + VM_SKIPPING]
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    mov rsi, rsp
    xor edx, edx
    call js_bind_pattern
    mov [rbx + VM_SKIPPING], r14d
    mov rdi, rsp
    call val_set_null
    cmp dword [rbx + VM_TOK_KIND], TOK_ASSIGN
    jne .var_more
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
    cmp dword [rbx + VM_SKIPPING], 0
    jne .var_more
    ; Save post-RHS lexer state
    mov rax, [rbx + VM_POS]
    mov [rsp + 40], rax
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 48], eax
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 56], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 64], rax
    mov rax, [rbx + VM_TOK_INT]
    mov [rsp + 72], rax
    ; Rewind and bind!
    mov eax, [rsp + 24]
    mov [rbx + VM_TOK_KIND], eax
    mov rax, [rsp + 32]
    mov [rbx + VM_POS], rax
    mov rdi, rbx
    mov rsi, rsp
    mov edx, [rsp + 120]
    call js_bind_pattern
    ; Restore post-RHS lexer state
    mov rax, [rsp + 40]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 48]
    mov [rbx + VM_TOK_KIND], eax
    mov rax, [rsp + 56]
    mov [rbx + VM_TOK_PTR], rax
    mov rax, [rsp + 64]
    mov [rbx + VM_TOK_LEN], rax
    mov rax, [rsp + 72]
    mov [rbx + VM_TOK_INT], rax

.var_more:
    cmp dword [rbx + VM_TOK_KIND], TOK_COMMA
    jne .opt_semi
    mov rdi, rbx
    call js_lex_next
    jmp .var_loop

.s_if:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov esi, TOK_LPAREN
    call js_expect
    test eax, eax
    jz .done
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_expr
    mov rdi, rbx
    mov esi, TOK_RPAREN
    call js_expect
    test eax, eax
    jz .done

    mov r12d, [rbx + VM_SKIPPING]
    test r12d, r12d
    jnz .if_skip_both
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
    mov rdi, rsp
    call val_is_truthy
    test eax, eax
    jz .if_false
    mov rdi, rbx
    call js_parse_stmt
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
    cmp dword [rbx + VM_TOK_KIND], KW_ELSE
    jne .done
    mov rdi, rbx
    call js_lex_next
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    call js_parse_stmt
    mov [rbx + VM_SKIPPING], r12d
    jmp .done
.if_false:
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    call js_parse_stmt
    mov [rbx + VM_SKIPPING], r12d
    cmp dword [rbx + VM_TOK_KIND], KW_ELSE
    jne .done
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    call js_parse_stmt
    jmp .done
.if_skip_both:
    mov rdi, rbx
    call js_parse_stmt
    cmp dword [rbx + VM_TOK_KIND], KW_ELSE
    jne .done
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    call js_parse_stmt
    jmp .done

.s_while:
    mov rdi, rbx
    call js_lex_next
    mov r12d, [rbx + VM_SKIPPING]
    cmp dword [rbx + VM_TOK_KIND], TOK_LPAREN
    jne .s_unexp
    mov r13, [rbx + VM_POS]
    test r12d, r12d
    jnz .while_skip_once

.while_loop:
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rbx + VM_RETURNING], 0
    jne .done
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
    mov [rbx + VM_POS], r13
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_expr
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
    mov rdi, rbx
    mov esi, TOK_RPAREN
    call js_expect
    test eax, eax
    jz .done
    mov rdi, rsp
    call val_is_truthy
    test eax, eax
    jz .while_exit
    ; Save body start pos so break/continue can skip cleanly
    mov rax, [rbx + VM_POS]
    mov [rsp + 64], rax
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 72], eax
    mov rdi, rbx
    call js_parse_stmt
    mov eax, [rbx + VM_BREAK_FLAG]
    test eax, eax
    jz .while_loop
    cmp qword [rbx + VM_BREAK_LBL_L], 0
    jne .while_lbl_brk
    mov dword [rbx + VM_BREAK_FLAG], 0
    cmp eax, 2                  ; continue -> next iteration
    je .while_loop
    ; break -> re-seek body start and skip body once
    mov rax, [rsp + 64]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 72]
    mov [rbx + VM_TOK_KIND], eax
    jmp .while_exit
.while_lbl_brk:
    ; Labeled break/continue: skip remaining body while preserving VM_BREAK_FLAG for outer label!
    push rax
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov rax, [rsp + 8 + 64]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 8 + 72]
    mov [rbx + VM_TOK_KIND], eax
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    call js_parse_stmt
    mov [rbx + VM_SKIPPING], r12d
    pop rax
    mov [rbx + VM_BREAK_FLAG], eax
    jmp .done

.while_exit:
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    call js_parse_stmt
    mov [rbx + VM_SKIPPING], r12d
    jmp .done

.while_skip_once:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_expr
    mov rdi, rbx
    mov esi, TOK_RPAREN
    call js_expect
    mov rdi, rbx
    call js_parse_stmt
    jmp .done

; --- do { ... } while (cond) ---
.s_dowhile:
    mov rdi, rbx
    call js_lex_next            ; consume 'do'
    mov r12d, [rbx + VM_SKIPPING]
    mov rax, [rbx + VM_POS]
    mov [rsp + 24], rax
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 32], eax
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 40], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 48], rax
    mov rax, [rbx + VM_TOK_INT]
    mov [rsp + 56], rax
    test r12d, r12d
    jnz .dw_skip_once
.dw_loop:
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rbx + VM_RETURNING], 0
    jne .done
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
    mov rax, [rsp + 24]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 32]
    mov [rbx + VM_TOK_KIND], eax
    mov rax, [rsp + 40]
    mov [rbx + VM_TOK_PTR], rax
    mov rax, [rsp + 48]
    mov [rbx + VM_TOK_LEN], rax
    mov rax, [rsp + 56]
    mov [rbx + VM_TOK_INT], rax
    mov rdi, rbx
    call js_parse_stmt
    mov eax, [rbx + VM_BREAK_FLAG]
    test eax, eax
    jz .dw_cond
    cmp qword [rbx + VM_BREAK_LBL_L], 0
    jne .dw_lbl_brk
    mov dword [rbx + VM_BREAK_FLAG], 0
    cmp eax, 2                  ; continue -> check while(cond)
    je .dw_cond
    ; break -> skip remaining body/while(cond)
    mov rax, [rsp + 24]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 32]
    mov [rbx + VM_TOK_KIND], eax
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    call js_parse_stmt
    cmp dword [rbx + VM_TOK_KIND], KW_WHILE
    jne .dw_rest_s
    mov rdi, rbx
    call js_lex_next
    jmp .dw_skip_cond
.dw_lbl_brk:
    push rax
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov rax, [rsp + 8 + 24]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 8 + 32]
    mov [rbx + VM_TOK_KIND], eax
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    call js_parse_stmt
    cmp dword [rbx + VM_TOK_KIND], KW_WHILE
    jne .dw_lb_rest
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov esi, TOK_LPAREN
    call js_expect
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_expr
    mov rdi, rbx
    mov esi, TOK_RPAREN
    call js_expect
.dw_lb_rest:
    mov [rbx + VM_SKIPPING], r12d
    pop rax
    mov [rbx + VM_BREAK_FLAG], eax
    jmp .done
.dw_skip_cond:
    mov rdi, rbx
    mov esi, TOK_LPAREN
    call js_expect
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_expr
    mov rdi, rbx
    mov esi, TOK_RPAREN
    call js_expect
.dw_rest_s:
    mov [rbx + VM_SKIPPING], r12d
    jmp .opt_semi
.dw_cond:
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rbx + VM_RETURNING], 0
    jne .done
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
    cmp dword [rbx + VM_TOK_KIND], KW_WHILE
    jne .s_unexp
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov esi, TOK_LPAREN
    call js_expect
    test eax, eax
    jz .done
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_expr
    mov rdi, rbx
    mov esi, TOK_RPAREN
    call js_expect
    test eax, eax
    jz .done
    mov rdi, rsp
    call val_is_truthy
    test eax, eax
    jnz .dw_loop
    jmp .opt_semi
.dw_skip_once:
    mov rdi, rbx
    call js_parse_stmt
    cmp dword [rbx + VM_TOK_KIND], KW_WHILE
    jne .opt_semi
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov esi, TOK_LPAREN
    call js_expect
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_expr
    mov rdi, rbx
    mov esi, TOK_RPAREN
    call js_expect
    jmp .opt_semi

; --- switch (expr) { case v: ... default: ... } ---
.s_switch:
    mov rdi, rbx
    call js_lex_next            ; consume 'switch'
    mov rdi, rbx
    mov esi, TOK_LPAREN
    call js_expect
    test eax, eax
    jz .done
    mov rdi, rbx
    mov rsi, rsp                ; discriminant value in [rsp..23]
    call js_parse_expr
    mov rdi, rbx
    mov esi, TOK_RPAREN
    call js_expect
    test eax, eax
    jz .done
    cmp dword [rbx + VM_TOK_KIND], TOK_LBRACE
    jne .s_unexp
    ; Scan matching '}' so break jumps straight out cleanly!
    mov rdi, rbx
    call vm_scan_brace
    test rax, rax
    js .s_unexp
    inc rax
    mov [rsp + 24], rax         ; pos right after switch's '}'
    mov rdi, rbx
    call js_lex_next            ; consume '{'

    mov r12d, [rbx + VM_SKIPPING]
    test r12d, r12d
    jnz .sw_skip_body
    ; Pass 1: find matching case (or remember default pos)
    xor r14d, r14d              ; matched = 0
    mov qword [rsp + 32], 0     ; default_pos = 0 (not seen)
.sw_loop:
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rbx + VM_RETURNING], 0
    jne .done
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
    cmp dword [rbx + VM_BREAK_FLAG], 0
    jne .sw_break
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_RBRACE
    je .sw_end_pass
    cmp eax, TOK_EOF
    je .s_unexp
    cmp eax, KW_CASE
    je .sw_case
    cmp eax, KW_DEFAULT
    je .sw_default
    ; Statement inside case/default
    test r14d, r14d
    jz .sw_skip_st
    mov rdi, rbx
    call js_parse_stmt
    jmp .sw_loop
.sw_skip_st:
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    call js_parse_stmt
    mov dword [rbx + VM_SKIPPING], 0
    jmp .sw_loop
.sw_case:
    mov rdi, rbx
    call js_lex_next            ; consume 'case'
    test r14d, r14d
    jnz .sw_case_fall
    mov rdi, rbx
    lea rsi, [rsp + 96]         ; case val
    call js_parse_expr
    mov rdi, rbx
    mov esi, TOK_COLON
    call js_expect
    test eax, eax
    jz .done
    mov rdi, rsp
    lea rsi, [rsp + 96]
    call vm_val_strict_eq
    test eax, eax
    jz .sw_loop
    mov r14d, 1                 ; matched!
    jmp .sw_loop
.sw_case_fall:
    ; Already matched (fallthrough): skip case expr & ':'
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    lea rsi, [rsp + 96]
    call js_parse_expr
    mov dword [rbx + VM_SKIPPING], 0
    mov rdi, rbx
    mov esi, TOK_COLON
    call js_expect
    jmp .sw_loop
.sw_default:
    mov rdi, rbx
    call js_lex_next            ; consume 'default'
    mov rdi, rbx
    mov esi, TOK_COLON
    call js_expect
    test eax, eax
    jz .done
    test r14d, r14d
    jnz .sw_loop                ; already falling through
    ; Record default body position in case no later `case` matches
    mov rax, [rbx + VM_POS]
    mov [rsp + 32], rax
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 40], eax
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 48], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 56], rax
    mov rax, [rbx + VM_TOK_INT]
    mov [rsp + 64], rax
    jmp .sw_loop
.sw_end_pass:
    ; If no case matched and we saw a default:, jump to default and run!
    test r14d, r14d
    jnz .sw_exit_ok
    cmp qword [rsp + 32], 0
    je .sw_exit_ok
    mov rax, [rsp + 32]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 40]
    mov [rbx + VM_TOK_KIND], eax
    mov rax, [rsp + 48]
    mov [rbx + VM_TOK_PTR], rax
    mov rax, [rsp + 56]
    mov [rbx + VM_TOK_LEN], rax
    mov rax, [rsp + 64]
    mov [rbx + VM_TOK_INT], rax
    mov qword [rsp + 32], 0
    mov r14d, 1
    jmp .sw_loop
.sw_break:
    ; Clear unlabeled break (only break == 1 with no label)
    cmp dword [rbx + VM_BREAK_FLAG], 1
    jne .sw_exit_pos
    cmp qword [rbx + VM_BREAK_LBL_L], 0
    jne .sw_exit_pos
    mov dword [rbx + VM_BREAK_FLAG], 0
.sw_exit_pos:
    mov rax, [rsp + 24]
    mov [rbx + VM_POS], rax
    mov rdi, rbx
    call js_lex_next
    jmp .done
.sw_exit_ok:
    mov rdi, rbx
    call js_lex_next            ; consume '}'
    jmp .done
.sw_skip_body:
    mov rax, [rsp + 24]
    mov [rbx + VM_POS], rax
    mov rdi, rbx
    call js_lex_next
    jmp .done

; --- for (init; cond; step) OR for (k in obj) OR for (v of iterable) ---
.s_for:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov esi, TOK_LPAREN
    call js_expect
    test eax, eax
    jz .done

    mov r12d, [rbx + VM_SKIPPING]
    mov eax, [rbx + VM_CUR_SCOPE]
    mov [rsp + 80], eax
    mov eax, [rbx + VM_SCOPE_DEPTH]
    mov [rsp + 84], eax
    test r12d, r12d
    jnz .for_chk_inof
    mov rdi, rbx
    mov esi, [rsp + 80]
    xor edx, edx
    call vm_scope_new
    mov [rbx + VM_CUR_SCOPE], eax
    inc dword [rbx + VM_SCOPE_DEPTH]

.for_chk_inof:
    ; Lookahead to detect `for ([var|let|const] ident in/of expr)`!
    mov rax, [rbx + VM_POS]
    mov [rsp + 24], rax
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 32], eax
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 40], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 48], rax
    mov rax, [rbx + VM_TOK_INT]
    mov [rsp + 56], rax

    mov dword [rsp + 120], 2    ; decl_mode: 2=assign, 0=let/const, 1=var
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, KW_VAR
    je .fio_var
    cmp eax, KW_LET
    je .fio_let
    cmp eax, KW_CONST
    je .fio_let
    cmp eax, TOK_IDENT
    je .fio_id
    jmp .for_not_inof
.fio_var:
    mov dword [rsp + 120], 1
    mov rdi, rbx
    call js_lex_next
    jmp .fio_id
.fio_let:
    mov dword [rsp + 120], 0
    mov rdi, rbx
    call js_lex_next
.fio_id:
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_LBRACK
    je .fio_destr_pat
    cmp eax, TOK_LBRACE
    je .fio_destr_pat
    cmp eax, TOK_IDENT
    jne .for_restore_classic
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 96], rax         ; loop var name ptr
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 104], rax        ; loop var name len
    mov rdi, rbx
    call js_lex_next
    jmp .fio_chk_inof
.fio_destr_pat:
    ; Scan balanced [...] or {...} destructuring pattern for `for (let [a,b] of ...)`
    mov rax, [rbx + VM_POS]
    dec rax
    add rax, [rbx + VM_SRC]
    mov [rsp + 96], rax         ; pat_ptr (starts at '[' or '{')
    mov r14d, 1                 ; depth = 1
.fio_dp_l:
    mov rdi, rbx
    call js_lex_next
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_EOF
    je .for_restore_classic
    cmp eax, TOK_LBRACK
    je .fio_dp_inc
    cmp eax, TOK_LBRACE
    je .fio_dp_inc
    cmp eax, TOK_RBRACK
    je .fio_dp_dec
    cmp eax, TOK_RBRACE
    je .fio_dp_dec
    jmp .fio_dp_l
.fio_dp_inc:
    inc r14d
    jmp .fio_dp_l
.fio_dp_dec:
    dec r14d
    jnz .fio_dp_l
    mov rax, [rbx + VM_POS]
    add rax, [rbx + VM_SRC]
    sub rax, [rsp + 96]
    mov [rsp + 104], rax        ; pat_len
    or dword [rsp + 120], 4     ; bit 2 = destructuring pattern!
    mov rdi, rbx
    call js_lex_next
.fio_chk_inof:
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, KW_IN
    je .fio_is_in
    cmp eax, TOK_IDENT
    jne .for_restore_classic
    cmp qword [rbx + VM_TOK_LEN], 2
    jne .for_restore_classic
    mov rcx, [rbx + VM_TOK_PTR]
    cmp word [rcx], 'of'
    jne .for_restore_classic
    mov dword [rsp + 124], 1    ; is_of = 1
    jmp .fio_parse_rhs
.fio_is_in:
    mov dword [rsp + 124], 0    ; is_of = 0 (for..in)
.fio_parse_rhs:
    mov rdi, rbx
    call js_lex_next            ; consume 'in' / 'of'
    mov rdi, rbx
    mov rsi, rsp                ; target obj/iterable in [rsp..23]
    call js_parse_expr
    mov rdi, rbx
    mov esi, TOK_RPAREN
    call js_expect
    test eax, eax
    jz .for_pop_scope
    test r12d, r12d
    jnz .fio_skip_body
    ; Collect keys (for..in) or elements (for..of) into temp array [rsp+128]
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 128], eax
    cmp dword [rsp + 124], 1
    je .fio_collect_of
    ; Collect keys for `for (k in obj)`
    mov eax, [rsp + VAL_TYPE]
    cmp eax, JVT_HOBJ
    je .fio_in_hobj
    cmp eax, JVT_ARR
    je .fio_in_arr
    jmp .fio_run
.fio_in_hobj:
    mov eax, [rsp + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .fio_run
    imul rcx, rax, HOBJ_SIZE
    lea r8, [rbx + VM_OBJS_OFF + rcx]
    xor ecx, ecx
.fio_ih_l:
    cmp ecx, [r8 + HOBJ_PROP_COUNT]
    jae .fio_run
    imul rax, rcx, PROP_SIZE
    mov rdi, [r8 + HOBJ_PROPS_PTR]
    mov r9, [rdi + rax + PROP_KEY_PTR]
    mov r10, [rdi + rax + PROP_KEY_LEN]
    ; Skip VM-internal metadata keys (__proto__, __ptgt__, __ctor__, __super__, etc.)
    mov rdi, r9
    mov rsi, r10
    call vm_is_internal_key
    test eax, eax
    jnz .fio_ih_n
.fio_ih_p:
    push rcx
    push r8
    sub rsp, 32
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], r9
    mov [rsp + VAL_LEN], r10
    mov rdi, rbx
    mov esi, [rsp + 32 + 16 + 128]
    mov rdx, rsp
    call vm_harr_push
    add rsp, 32
    pop r8
    pop rcx
.fio_ih_n:
    inc ecx
    jmp .fio_ih_l
.fio_in_arr:
    mov eax, [rsp + VAL_DATA]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r8d, [r11 +  rax + HARR_LEN]
    pop r11
    xor ecx, ecx
.fio_ia_l:
    cmp ecx, r8d
    jae .fio_run
    push rcx
    push r8
    sub rsp, 48
    mov rdi, rcx
    lea rsi, [rsp + 24]
    call i64_to_dec
    mov rdi, rbx
    lea rsi, [rsp + 24]
    mov rdx, rax
    push rax
    call vm_arena_strdup
    pop rdx
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov [rsp + VAL_LEN], rdx
    mov rdi, rbx
    mov esi, [rsp + 48 + 16 + 128]
    mov rdx, rsp
    call vm_harr_push
    add rsp, 48
    pop r8
    pop rcx
    inc ecx
    jmp .fio_ia_l
.fio_collect_of:
    mov rdi, rbx
    mov esi, [rsp + 128]
    mov rdx, rsp
    call vm_harr_push_spread
.fio_run:
    ; Save body start pos/tok
    mov rax, [rbx + VM_POS]
    mov [rsp + 24], rax
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 32], eax
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 40], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 48], rax
    mov rax, [rbx + VM_TOK_INT]
    mov [rsp + 56], rax
    mov eax, [rsp + 128]
    test eax, eax
    js .fio_skip_body
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .fio_skip_body
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r14d, [r11 +  rax + HARR_LEN] ; count
    pop r11
    xor r15d, r15d
    test r14d, r14d
    jz .fio_skip_body
.fio_loop:
    cmp r15d, r14d
    jae .for_pop_scope
    cmp dword [rbx + VM_ERROR], 0
    jne .for_pop_scope
    cmp dword [rbx + VM_RETURNING], 0
    jne .for_pop_scope
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .for_pop_scope
    mov rdi, rbx
    mov esi, [rsp + 128]
    mov edx, r15d
    mov rcx, rsp
    call vm_harr_get
    mov eax, [rsp + 120]
    test eax, 4
    jnz .fio_bind_destr
    mov rdi, rbx
    mov rsi, [rsp + 96]
    mov rdx, [rsp + 104]
    mov rcx, rsp
    cmp eax, 0
    je .fio_d0
    cmp eax, 1
    je .fio_d1
    call vm_set_var
    jmp .fio_exec
.fio_d0:
    call vm_decl_var
    jmp .fio_exec
.fio_d1:
    call vm_decl_var_fn
    jmp .fio_exec
.fio_bind_destr:
    ; Bind destructuring pattern [a, b, ...] or {a, b} to element in [rsp..23]
    push r14
    push r15
    sub rsp, 48                 ; [rsp..23]=elem_tmp, [rsp+24]=idx, [rsp+32]=pat_pos, [rsp+40]=pat_end
    mov r14, [rsp + 64 + 96]    ; pat_ptr
    mov r15, [rsp + 64 + 104]   ; pat_len
    lea rax, [r14 + r15 - 1]    ; pat_end (at closing ']' or '}')
    mov [rsp + 40], rax
    lea rax, [r14 + 1]          ; pat_pos (right after '[' or '{')
    mov [rsp + 32], rax
    mov qword [rsp + 24], 0     ; idx = 0
    cmp byte [r14], '['
    jne .fbd_obj
.fbd_arr_l:
    mov r8, [rsp + 32]
    mov r9, [rsp + 40]
.fbd_aws:
    cmp r8, r9
    jae .fbd_done
    movzx eax, byte [r8]
    cmp al, ' '
    jbe .fbd_awsi
    cmp al, ','
    jne .fbd_aid
    inc qword [rsp + 24]
.fbd_awsi:
    inc r8
    jmp .fbd_aws
.fbd_aid:
    mov r10, r8                 ; ident start
.fbd_aid_l:
    cmp r8, r9
    jae .fbd_aid_e
    movzx eax, byte [r8]
    cmp al, ','
    je .fbd_aid_e
    cmp al, ' '
    jbe .fbd_aid_e
    cmp al, '='
    je .fbd_aid_e
    inc r8
    jmp .fbd_aid_l
.fbd_aid_e:
    mov r11, r8
    sub r11, r10                ; ident len
    ; Skip to next ',' or end
.fbd_ask:
    cmp r8, r9
    jae .fbd_asave
    cmp byte [r8], ','
    je .fbd_acomma
    inc r8
    jmp .fbd_ask
.fbd_acomma:
    inc r8
.fbd_asave:
    mov [rsp + 32], r8
    test r11, r11
    jz .fbd_anext
    push r10
    push r11
    lea rdi, [rsp + 16]
    call val_set_null
    cmp dword [rsp + 16 + 64 + VAL_TYPE], JVT_ARR
    jne .fbd_abind
    mov rdi, rbx
    mov esi, [rsp + 16 + 64 + VAL_DATA]
    mov rdx, [rsp + 16 + 24]
    lea rcx, [rsp + 16]
    call vm_harr_get
.fbd_abind:
    pop rdx
    pop rsi
    mov rdi, rbx
    mov rcx, rsp
    mov eax, [rsp + 64 + 120]
    and eax, 3
    cmp eax, 1
    je .fbd_av
    call vm_decl_var
    jmp .fbd_anext
.fbd_av:
    call vm_decl_var_fn
.fbd_anext:
    inc qword [rsp + 24]
    jmp .fbd_arr_l
.fbd_obj:
    mov r8, [rsp + 32]
    mov r9, [rsp + 40]
.fbd_ows:
    cmp r8, r9
    jae .fbd_done
    movzx eax, byte [r8]
    cmp al, ' '
    jbe .fbd_owsi
    cmp al, ','
    jne .fbd_oid
.fbd_owsi:
    inc r8
    jmp .fbd_ows
.fbd_oid:
    mov r10, r8
.fbd_oid_l:
    cmp r8, r9
    jae .fbd_oid_e
    movzx eax, byte [r8]
    cmp al, ','
    je .fbd_oid_e
    cmp al, ':'
    je .fbd_oid_e
    cmp al, ' '
    jbe .fbd_oid_e
    cmp al, '='
    je .fbd_oid_e
    inc r8
    jmp .fbd_oid_l
.fbd_oid_e:
    mov r11, r8
    sub r11, r10                ; key len
    mov rcx, r10                ; alias ptr = key ptr
    mov rdx, r11                ; alias len = key len
    cmp r8, r9
    jae .fbd_osk
    cmp byte [r8], ':'
    jne .fbd_osk
    inc r8
.fbd_oaws:
    cmp r8, r9
    jae .fbd_osk
    cmp byte [r8], ' '
    ja .fbd_oa
    inc r8
    jmp .fbd_oaws
.fbd_oa:
    mov rcx, r8
.fbd_oal:
    cmp r8, r9
    jae .fbd_oae
    movzx eax, byte [r8]
    cmp al, ','
    je .fbd_oae
    cmp al, ' '
    jbe .fbd_oae
    cmp al, '='
    je .fbd_oae
    inc r8
    jmp .fbd_oal
.fbd_oae:
    mov rdx, r8
    sub rdx, rcx
.fbd_osk:
    cmp r8, r9
    jae .fbd_osave
    cmp byte [r8], ','
    je .fbd_ocomma
    inc r8
    jmp .fbd_osk
.fbd_ocomma:
    inc r8
.fbd_osave:
    mov [rsp + 32], r8
    test rdx, rdx
    jz .fbd_obj
    push rcx
    push rdx
    push r10
    push r11
    lea rdi, [rsp + 32]
    call val_set_null
    pop rcx                     ; key len
    pop rdx                     ; key ptr
    cmp dword [rsp + 16 + 64 + VAL_TYPE], JVT_HOBJ
    jne .fbd_obind
    mov rdi, rbx
    mov esi, [rsp + 16 + 64 + VAL_DATA]
    lea r8, [rsp + 16]
    call vm_hobj_get
.fbd_obind:
    pop rdx                     ; alias len
    pop rsi                     ; alias ptr
    mov rdi, rbx
    mov rcx, rsp
    mov eax, [rsp + 64 + 120]
    and eax, 3
    cmp eax, 1
    je .fbd_ov
    call vm_decl_var
    jmp .fbd_obj
.fbd_ov:
    call vm_decl_var_fn
    jmp .fbd_obj
.fbd_done:
    add rsp, 48
    pop r15
    pop r14
.fio_exec:
    mov eax, [rbx + VM_FN_COUNT]
    mov [rsp + 148], eax        ; track if a closure is created during this iteration
    mov rax, [rsp + 24]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 32]
    mov [rbx + VM_TOK_KIND], eax
    mov rax, [rsp + 40]
    mov [rbx + VM_TOK_PTR], rax
    mov rax, [rsp + 48]
    mov [rbx + VM_TOK_LEN], rax
    mov rax, [rsp + 56]
    mov [rbx + VM_TOK_INT], rax
    mov rdi, rbx
    call js_parse_stmt
    mov eax, [rbx + VM_BREAK_FLAG]
    test eax, eax
    jz .fio_next
    cmp qword [rbx + VM_BREAK_LBL_L], 0
    jne .fio_lbl_brk
    mov dword [rbx + VM_BREAK_FLAG], 0
    cmp eax, 2
    je .fio_next
    ; break -> skip body from start
    mov rax, [rsp + 24]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 32]
    mov [rbx + VM_TOK_KIND], eax
    jmp .fio_skip_body
.fio_lbl_brk:
    push rax
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov rax, [rsp + 8 + 24]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 8 + 32]
    mov [rbx + VM_TOK_KIND], eax
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    call js_parse_stmt
    mov [rbx + VM_SKIPPING], r12d
    pop rax
    mov [rbx + VM_BREAK_FLAG], eax
    jmp .for_pop_scope
.fio_next:
    ; ES6 per-iteration let/const scope: if a closure was created inside for(let/const x of/in),
    ; switch to a fresh scope for the next iteration so captured closures keep their own binding!
    mov eax, [rsp + 120]
    and eax, 3
    jnz .fio_inc
    mov eax, [rbx + VM_FN_COUNT]
    cmp eax, [rsp + 148]
    je .fio_inc
    mov rdi, rbx
    mov esi, [rsp + 80]
    xor edx, edx
    call vm_scope_new
    mov [rbx + VM_CUR_SCOPE], eax
.fio_inc:
    inc r15d
    jmp .fio_loop
.fio_skip_body:
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    call js_parse_stmt
    mov [rbx + VM_SKIPPING], r12d
    jmp .for_pop_scope

.for_restore_classic:
    mov rax, [rsp + 24]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 32]
    mov [rbx + VM_TOK_KIND], eax
    mov rax, [rsp + 40]
    mov [rbx + VM_TOK_PTR], rax
    mov rax, [rsp + 48]
    mov [rbx + VM_TOK_LEN], rax
    mov rax, [rsp + 56]
    mov [rbx + VM_TOK_INT], rax
.for_not_inof:
.for_init_chk:
    mov dword [rsp + 144], 0    ; is_let_for = 0
    cmp dword [rbx + VM_TOK_KIND], TOK_SEMI
    je .for_init_semi
    cmp dword [rbx + VM_TOK_KIND], KW_LET
    je .for_init_let
    cmp dword [rbx + VM_TOK_KIND], KW_CONST
    je .for_init_let
    cmp dword [rbx + VM_TOK_KIND], KW_VAR
    je .for_init_var
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_expr
    mov rdi, rbx
    mov esi, TOK_SEMI
    call js_expect
    test eax, eax
    jz .for_pop_scope
    jmp .for_after_init
.for_init_let:
    mov dword [rsp + 144], 1
.for_init_var:
    mov rdi, rbx
    call js_parse_stmt
    jmp .for_after_init
.for_init_semi:
    mov rdi, rbx
    call js_lex_next

.for_after_init:
    mov rax, [rbx + VM_POS]
    mov [rsp + 24], rax
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 32], eax
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 40], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 48], rax
    mov rax, [rbx + VM_TOK_INT]
    mov [rsp + 56], rax

    test r12d, r12d
    jnz .for_skip_once

.for_loop:
    cmp dword [rbx + VM_ERROR], 0
    jne .for_pop_scope
    cmp dword [rbx + VM_RETURNING], 0
    jne .for_pop_scope
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .for_pop_scope
    mov rax, [rsp + 24]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 32]
    mov [rbx + VM_TOK_KIND], eax
    mov rax, [rsp + 40]
    mov [rbx + VM_TOK_PTR], rax
    mov rax, [rsp + 48]
    mov [rbx + VM_TOK_LEN], rax
    mov rax, [rsp + 56]
    mov [rbx + VM_TOK_INT], rax

    mov r14d, 1
    cmp dword [rbx + VM_TOK_KIND], TOK_SEMI
    je .for_cond_semi
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_expr
    cmp dword [rbx + VM_ERROR], 0
    jne .for_pop_scope
    mov rdi, rsp
    call val_is_truthy
    mov r14d, eax
.for_cond_semi:
    cmp dword [rbx + VM_TOK_KIND], TOK_SEMI
    jne .s_unexp
    mov r13, [rbx + VM_POS]
    mov rdi, rbx
    call js_lex_next

    mov dword [rbx + VM_SKIPPING], 1
    cmp dword [rbx + VM_TOK_KIND], TOK_RPAREN
    je .for_step_rp
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_expr
.for_step_rp:
    mov [rbx + VM_SKIPPING], r12d
    mov rdi, rbx
    mov esi, TOK_RPAREN
    call js_expect
    test eax, eax
    jz .for_pop_scope

    test r14d, r14d
    jz .for_exit
    mov eax, [rbx + VM_FN_COUNT]
    mov [rsp + 148], eax        ; track if a closure is created during this iteration
    ; Save body start in case of break
    mov rax, [rbx + VM_POS]
    mov [rsp + 64], rax
    mov eax, [rbx + VM_TOK_KIND]
    mov [rsp + 72], eax
    mov rdi, rbx
    call js_parse_stmt
    cmp dword [rbx + VM_ERROR], 0
    jne .for_pop_scope
    cmp dword [rbx + VM_RETURNING], 0
    jne .for_pop_scope
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .for_pop_scope
    mov eax, [rbx + VM_BREAK_FLAG]
    test eax, eax
    jz .for_step
    cmp qword [rbx + VM_BREAK_LBL_L], 0
    jne .for_lbl_brk
    mov dword [rbx + VM_BREAK_FLAG], 0
    cmp eax, 2                  ; continue -> run step
    je .for_step
    ; break -> re-seek body start and skip body
    mov rax, [rsp + 64]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 72]
    mov [rbx + VM_TOK_KIND], eax
    jmp .for_exit
.for_lbl_brk:
    ; Labeled break/continue: skip remaining body while preserving VM_BREAK_FLAG for outer label!
    push rax
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov rax, [rsp + 8 + 64]
    mov [rbx + VM_POS], rax
    mov eax, [rsp + 8 + 72]
    mov [rbx + VM_TOK_KIND], eax
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    call js_parse_stmt
    mov [rbx + VM_SKIPPING], r12d
    pop rax
    mov [rbx + VM_BREAK_FLAG], eax
    jmp .for_pop_scope

.for_step:
    ; ES6 per-iteration let binding: if `for (let ...)` created any closure during the body,
    ; clone the loop scope BEFORE running the step (`g++`) so closures keep the old iteration's value!
    cmp dword [rsp + 144], 0
    je .for_step_go
    mov eax, [rbx + VM_FN_COUNT]
    cmp eax, [rsp + 148]
    je .for_step_go
    mov rdi, rbx
    mov esi, [rbx + VM_CUR_SCOPE]
    mov edx, [rsp + 80]
    call vm_scope_clone
    test eax, eax
    js .for_step_go
    mov [rbx + VM_CUR_SCOPE], eax
.for_step_go:
    mov [rbx + VM_POS], r13
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], TOK_RPAREN
    je .for_loop
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_expr
    jmp .for_loop

.for_exit:
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    call js_parse_stmt
    mov [rbx + VM_SKIPPING], r12d
.for_pop_scope:
    test r12d, r12d
    jnz .done
    mov eax, [rsp + 80]
    mov [rbx + VM_CUR_SCOPE], eax
    mov eax, [rsp + 84]
    mov [rbx + VM_SCOPE_DEPTH], eax
    jmp .done

.for_skip_once:
    cmp dword [rbx + VM_TOK_KIND], TOK_SEMI
    je .fs1
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_expr
.fs1:
    mov rdi, rbx
    mov esi, TOK_SEMI
    call js_expect
    cmp dword [rbx + VM_TOK_KIND], TOK_RPAREN
    je .fs2
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_expr
.fs2:
    mov rdi, rbx
    mov esi, TOK_RPAREN
    call js_expect
    mov rdi, rbx
    call js_parse_stmt
    jmp .done

; --- try { ... } catch (e) { ... } [finally { ... }] ---
.s_try:
    mov rdi, rbx
    call js_lex_next            ; consume 'try'
    cmp dword [rbx + VM_TOK_KIND], TOK_LBRACE
    jne .s_unexp
    ; Scan matching '}' BEFORE executing try block so mid-block errors jump right to catch!
    mov rdi, rbx
    call vm_scan_brace
    test rax, rax
    js .s_unexp
    inc rax
    mov [rsp + 24], rax         ; pos right after try's '}'
    mov r12d, [rbx + VM_SKIPPING]
    mov eax, [rbx + VM_CUR_SCOPE]
    mov [rsp + 32], eax
    mov eax, [rbx + VM_SCOPE_DEPTH]
    mov [rsp + 36], eax

    ; Execute try block
    mov rdi, rbx
    call js_parse_stmt

    ; If async function suspended inside try block: unwind cleanly WITHOUT running catch or finally!
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    je .try_not_susp
    mov eax, [rsp + 32]
    mov [rbx + VM_CUR_SCOPE], eax
    mov eax, [rsp + 36]
    mov [rbx + VM_SCOPE_DEPTH], eax
    jmp .done
.try_not_susp:

    ; Check if exception or abrupt return/break/continue occurred inside try block
    xor r14d, r14d              ; caught = 0
    test r12d, r12d
    jnz .try_chk_catch
    mov eax, [rbx + VM_ERROR]
    test eax, eax
    jnz .try_handle_err
    ; If return/break/continue exited try block early, advance VM_POS past try's '}'
    ; so catch can be skipped and finally will ALWAYS execute!
    cmp dword [rbx + VM_RETURNING], 0
    jne .try_abrupt_reseek
    cmp dword [rbx + VM_BREAK_FLAG], 0
    je .try_chk_catch
.try_abrupt_reseek:
    mov eax, [rsp + 32]
    mov [rbx + VM_CUR_SCOPE], eax
    mov eax, [rsp + 36]
    mov [rbx + VM_SCOPE_DEPTH], eax
    mov rax, [rsp + 24]
    mov [rbx + VM_POS], rax
    mov rdi, rbx
    call js_lex_next
    jmp .try_chk_catch
.try_handle_err:
    ; Never catch wall-clock deadline aborts in JS try/catch — unwind straight out!
    cmp dword [rel g_js_timed_out], 0
    jne .done
    mov r14d, 1                 ; caught = 1
    cmp eax, 2
    je .try_got_tval
    ; Runtime/parse error (VM_ERROR == 1): build JVT_STR from VM_ERR_MSG
    mov rdi, rbx
    lea rsi, [rbx + VM_ERR_MSG]
    mov edx, [rbx + VM_ERR_LEN]
    call vm_arena_strdup
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov eax, [rbx + VM_ERR_LEN]
    mov [rsp + VAL_LEN], rax
    jmp .try_clear_err
.try_got_tval:
    mov rdi, rsp
    lea rsi, [rbx + VM_THROW_VAL]
    call val_copy
.try_clear_err:
    mov dword [rbx + VM_ERROR], 0
    mov dword [rbx + VM_RETURNING], 0
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov eax, [rsp + 32]
    mov [rbx + VM_CUR_SCOPE], eax
    mov eax, [rsp + 36]
    mov [rbx + VM_SCOPE_DEPTH], eax
    mov rax, [rsp + 24]
    mov [rbx + VM_POS], rax
    mov rdi, rbx
    call js_lex_next

.try_chk_catch:
    cmp dword [rbx + VM_TOK_KIND], KW_CATCH
    jne .try_chk_finally
    mov rdi, rbx
    call js_lex_next            ; consume 'catch'
    mov qword [rsp + 40], 0     ; err var name ptr
    mov qword [rsp + 48], 0     ; err var name len
    cmp dword [rbx + VM_TOK_KIND], TOK_LPAREN
    jne .catch_body
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], TOK_IDENT
    jne .s_unexp
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 40], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 48], rax
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov esi, TOK_RPAREN
    call js_expect
    test eax, eax
    jz .done
.catch_body:
    test r14d, r14d
    jz .skip_catch
    ; Execute catch block with err var bound in its own lexical scope
    mov r13d, [rbx + VM_CUR_SCOPE]
    mov r15d, [rbx + VM_SCOPE_DEPTH]
    mov rdi, rbx
    mov esi, r13d
    xor edx, edx
    call vm_scope_new
    mov [rbx + VM_CUR_SCOPE], eax
    inc dword [rbx + VM_SCOPE_DEPTH]
    cmp qword [rsp + 48], 0
    je .run_catch
    mov rdi, rbx
    mov rsi, [rsp + 40]
    mov rdx, [rsp + 48]
    mov rcx, rsp
    call vm_decl_var
.run_catch:
    ; Scan catch block matching '}' so abrupt return/throw in catch still reaches finally
    mov qword [rsp + 56], -1
    cmp dword [rbx + VM_TOK_KIND], TOK_LBRACE
    jne .rc_exec
    mov rdi, rbx
    call vm_scan_brace
    test rax, rax
    js .rc_exec
    inc rax
    mov [rsp + 56], rax
.rc_exec:
    mov rdi, rbx
    call js_parse_stmt
    mov [rbx + VM_CUR_SCOPE], r13d
    mov [rbx + VM_SCOPE_DEPTH], r15d
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
    xor r14d, r14d              ; handled by catch
    ; If catch exited abruptly (return/break/throw), reposition right after catch's '}'
    cmp qword [rsp + 56], 0
    jl .try_chk_finally
    cmp dword [rbx + VM_ERROR], 0
    jne .rc_reseek
    cmp dword [rbx + VM_RETURNING], 0
    jne .rc_reseek
    cmp dword [rbx + VM_BREAK_FLAG], 0
    je .try_chk_finally
.rc_reseek:
    mov rax, [rsp + 56]
    mov [rbx + VM_POS], rax
    mov rdi, rbx
    call js_lex_next
    jmp .try_chk_finally
.skip_catch:
    ; Skip catch block even if VM_RETURNING/VM_BREAK_FLAG is set
    mov r13d, [rbx + VM_RETURNING]
    mov r15d, [rbx + VM_BREAK_FLAG]
    mov dword [rbx + VM_RETURNING], 0
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov dword [rbx + VM_SKIPPING], 1
    mov rdi, rbx
    call js_parse_stmt
    mov [rbx + VM_SKIPPING], r12d
    mov [rbx + VM_RETURNING], r13d
    mov [rbx + VM_BREAK_FLAG], r15d

.try_chk_finally:
    cmp dword [rbx + VM_TOK_KIND], KW_FINALLY
    jne .try_rethrow
    mov rdi, rbx
    call js_lex_next
    test r12d, r12d
    jnz .fin_skip
    ; Save pending abrupt completion (return/break/continue/throw) while running finally!
    sub rsp, 64
    mov eax, [rbx + VM_RETURNING]
    mov [rsp + 0], eax
    mov eax, [rbx + VM_BREAK_FLAG]
    mov [rsp + 4], eax
    mov eax, [rbx + VM_ERROR]
    mov [rsp + 8], eax
    lea rdi, [rsp + 16]
    lea rsi, [rbx + VM_RET_VAL]
    call val_copy
    lea rdi, [rsp + 40]
    lea rsi, [rbx + VM_THROW_VAL]
    call val_copy
    mov dword [rbx + VM_RETURNING], 0
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov dword [rbx + VM_ERROR], 0
    mov rdi, rbx
    call js_parse_stmt
    ; If async suspended inside finally, unwind immediately without restoring saved completion
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    je .fin_not_susp
    add rsp, 64
    jmp .done
.fin_not_susp:
    ; If finally itself did not abruptly complete, restore saved completion
    cmp dword [rbx + VM_ERROR], 0
    jne .fin_override
    cmp dword [rbx + VM_RETURNING], 0
    jne .fin_override
    cmp dword [rbx + VM_BREAK_FLAG], 0
    jne .fin_override
    mov eax, [rsp + 0]
    mov [rbx + VM_RETURNING], eax
    mov eax, [rsp + 4]
    mov [rbx + VM_BREAK_FLAG], eax
    mov eax, [rsp + 8]
    mov [rbx + VM_ERROR], eax
    lea rdi, [rbx + VM_RET_VAL]
    lea rsi, [rsp + 16]
    call val_copy
    lea rdi, [rbx + VM_THROW_VAL]
    lea rsi, [rsp + 40]
    call val_copy
    jmp .fin_done
.fin_override:
    xor r14d, r14d              ; finally's own throw/return overrides pending try throw
.fin_done:
    add rsp, 64
    jmp .try_rethrow
.fin_skip:
    mov rdi, rbx
    call js_parse_stmt
.try_rethrow:
    test r14d, r14d
    jz .done
    ; Uncaught exception (try without catch) -> re-raise
    lea rdi, [rbx + VM_THROW_VAL]
    mov rsi, rsp
    call val_copy
    mov dword [rbx + VM_ERROR], 2
    jmp .done

; --- throw expr; ---
.s_throw:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_expr
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
    cmp dword [rbx + VM_SKIPPING], 0
    jne .opt_semi
    lea rdi, [rbx + VM_THROW_VAL]
    mov rsi, rsp
    call val_copy
    ; Also populate VM_ERR_MSG in case uncaught!
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 40]
    lea rcx, [rsp + 48]
    call val_to_str
    mov rax, [rsp + 48]
    cmp rax, 63
    jbe .th_l
    mov rax, 63
.th_l:
    mov [rbx + VM_ERR_LEN], eax
    lea rdi, [rbx + VM_ERR_MSG]
    mov rsi, [rsp + 40]
    mov rdx, rax
    push rax
    call mem_copy
    pop rax
    mov byte [rbx + VM_ERR_MSG + rax], 0
    mov dword [rbx + VM_ERROR], 2
    cmp dword [rel g_js_trace], 0
    je .done
    mov rdi, rbx
    call vm_tr_result
    jmp .done

.s_break:
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_SKIPPING], 0
    jne .sb_skip_lbl
    mov qword [rbx + VM_BREAK_LBL_L], 0
    cmp dword [rbx + VM_TOK_KIND], TOK_IDENT
    jne .sb_set
    mov rax, [rbx + VM_TOK_PTR]
    mov [rbx + VM_BREAK_LBL_P], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rbx + VM_BREAK_LBL_L], rax
    mov rdi, rbx
    call js_lex_next
.sb_set:
    mov dword [rbx + VM_BREAK_FLAG], 1
    jmp .opt_semi
.sb_skip_lbl:
    cmp dword [rbx + VM_TOK_KIND], TOK_IDENT
    jne .opt_semi
    mov rdi, rbx
    call js_lex_next
    jmp .opt_semi

.s_continue:
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_SKIPPING], 0
    jne .sb_skip_lbl
    mov qword [rbx + VM_BREAK_LBL_L], 0
    cmp dword [rbx + VM_TOK_KIND], TOK_IDENT
    jne .sc_set
    mov rax, [rbx + VM_TOK_PTR]
    mov [rbx + VM_BREAK_LBL_P], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rbx + VM_BREAK_LBL_L], rax
    mov rdi, rbx
    call js_lex_next
.sc_set:
    mov dword [rbx + VM_BREAK_FLAG], 2
    jmp .opt_semi

.s_func:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    mov edx, 1
    call js_parse_func_lit
    jmp .done

.s_class:
    mov rdi, rbx
    call js_parse_class_stmt
    jmp .done

.s_async:
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], KW_FUNCTION
    jne .s_unexp
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    mov edx, 1
    call js_parse_func_lit
    cmp dword [rsp + VAL_TYPE], JVT_FN
    jne .done
    mov eax, [rsp + VAL_DATA]
    imul rax, FN_SIZE
    or dword [rbx + VM_FUNCS_OFF + rax + FN_FLAGS], FN_FLAG_ASYNC
    jmp .done

.s_return:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rsp
    call val_set_null
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_SEMI
    je .ret_fin
    cmp eax, TOK_RBRACE
    je .ret_fin
    cmp eax, TOK_EOF
    je .ret_fin
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_expr
.ret_fin:
    cmp dword [rbx + VM_ASYNC_SUSP], 0
    jne .done
    cmp dword [rbx + VM_SKIPPING], 0
    jne .opt_semi
    lea rdi, [rbx + VM_RET_VAL]
    mov rsi, rsp
    call val_copy
    mov dword [rbx + VM_RETURNING], 1
    jmp .opt_semi

.opt_semi:
    cmp dword [rbx + VM_TOK_KIND], TOK_SEMI
    jne .done
    mov rdi, rbx
    call js_lex_next
    jmp .done

.s_unexp:
    mov rdi, rbx
    lea rsi, [rel err_unexpected]
    call vm_set_error

.done:
    add rsp, 160
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; js_eval(rdi=doc, rsi=code, rdx=code_len, rcx=out_buf, r8=out_cap, r9=out_len_ptr) -> rax=0/-1
; ============================================================================
js_eval:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov [rsp], rcx
    mov [rsp + 8], r8
    mov [rsp + 16], r9
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx

    cmp qword [r12 + DOC_JS_VM_PTR], 0
    jne .have_vm
    mov rdi, r12
    call js_vm_init
    test rax, rax
    js .init_err
.have_vm:
    mov rbx, [r12 + DOC_JS_VM_PTR]
    mov rdi, rbx
    call vm_maybe_gc
    mov rdi, rbx
    call es_rtc_poll_all

    ; Copy script source once into persistent VM arena so all zero-copy FN_BODY_PTR slices stay valid!
    test r14, r14
    jz .src_pinned
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r14
    call vm_arena_strdup
    test rax, rax
    jz .src_pinned
    mov r13, rax
.src_pinned:
    mov [rbx + VM_SRC], r13
    mov [rbx + VM_SRC_LEN], r14
    mov qword [rbx + VM_POS], 0
    mov dword [rbx + VM_CAN_REGEX], 1
    mov dword [rbx + VM_STEPS], 0
    mov dword [rbx + VM_ERROR], 0
    mov dword [rbx + VM_RETURNING], 0
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov dword [rbx + VM_CALL_DEPTH], 0
    mov dword [rbx + VM_SCOPE_DEPTH], 0
    mov dword [rbx + VM_SKIPPING], 0
    mov dword [rbx + VM_ERR_LEN], 0
    lea rdi, [rbx + VM_LAST_VAL]
    call val_set_null
    lea rdi, [rbx + VM_RET_VAL]
    call val_set_null

    ; Hoist top-level function declarations before running statements!
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r14
    call vm_hoist_body

    mov rdi, rbx
    call js_lex_next
.eval_loop:
    cmp dword [rbx + VM_TOK_KIND], TOK_EOF
    je .eval_done
    cmp dword [rbx + VM_ERROR], 0
    jne .eval_done
    cmp dword [rbx + VM_RETURNING], 0
    jne .eval_done
    cmp dword [rbx + VM_BREAK_FLAG], 0
    jne .eval_done
    mov rdi, rbx
    call vm_maybe_gc
    push qword [rbx + VM_POS]
    push qword [rbx + VM_TOK_KIND]
    mov rdi, rbx
    call js_parse_stmt
    pop rcx
    pop rax
    cmp dword [rbx + VM_ERROR], 0
    jne .eval_done
    cmp dword [rbx + VM_TOK_KIND], TOK_EOF
    je .eval_done
    cmp dword [rbx + VM_RETURNING], 0
    jne .eval_done
    cmp dword [rbx + VM_BREAK_FLAG], 0
    jne .eval_done
    cmp rax, [rbx + VM_POS]
    jne .eval_loop
    cmp ecx, [rbx + VM_TOK_KIND]
    jne .eval_loop
    mov rdi, rbx
    lea rsi, [rel err_syntax]
    call vm_set_error
    jmp .eval_done

.eval_done:
    cmp dword [rbx + VM_ERROR], 0
    jne .eval_err
    mov rdi, rbx
    call vm_drain_microtasks
    cmp dword [rbx + VM_ERROR], 0
    jne .eval_err

    cmp qword [rsp], 0
    je .ret_ok_len
    cmp qword [rsp + 8], 0
    je .ret_ok_len
    mov rdi, rbx
    lea rsi, [rbx + VM_LAST_VAL]
    lea rdx, [rsp + 24]
    lea rcx, [rsp + 32]
    call val_to_str
    mov rcx, [rsp + 32]
    mov rdx, [rsp + 8]
    dec rdx
    cmp rcx, rdx
    cmova rcx, rdx
    mov rdi, [rsp]
    mov rsi, [rsp + 24]
    mov rdx, rcx
    push rcx
    call mem_copy
    pop rcx
    mov rdi, [rsp]
    mov byte [rdi + rcx], 0
    mov rax, [rsp + 16]
    cmp rax, 0x10000
    jb .ret_ok
    mov [rax], rcx
    jmp .ret_ok

.ret_ok_len:
    mov rax, [rsp + 16]
    cmp rax, 0x10000
    jb .ret_ok
    mov qword [rax], 0
.ret_ok:
    xor eax, eax
    jmp .ret

.eval_err:
    cmp qword [rsp], 0
    je .err_len0
    cmp qword [rsp + 8], 0
    je .err_len0
    mov ecx, [rbx + VM_ERR_LEN]
    mov rdx, [rsp + 8]
    dec rdx
    cmp rcx, rdx
    cmova rcx, rdx
    mov rdi, [rsp]
    lea rsi, [rbx + VM_ERR_MSG]
    mov rdx, rcx
    push rcx
    call mem_copy
    pop rcx
    mov rdi, [rsp]
    mov byte [rdi + rcx], 0
    mov rax, [rsp + 16]
    cmp rax, 0x10000
    jb .init_err
    mov [rax], rcx
    jmp .init_err
.err_len0:
    mov rax, [rsp + 16]
    cmp rax, 0x10000
    jb .init_err
    mov qword [rax], 0
.init_err:
    mov rax, -1
.ret:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: js_fire_ev_and_prop(rdi=vm, esi=target_id, rdx=ev_type_ptr,
;                               rcx=ev_type_len, r8d=bubbles, r9=onprop_cstr)
; Dispatches DOM Event via es_dispatch_event AND invokes optional .on* property
; (window.onload for target_id=-2, or node expando .onload/.onerror for >=0).
; ============================================================================
global js_fire_ev_and_prop
js_fire_ev_and_prop:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 120                ; [rsp+0..23]=ev_val, [24..47]=fn_val, [48..71]=this_val, [72..95]=ret_val
    mov rbx, rdi                ; vm
    mov r12d, esi               ; target_id
    mov r13, rdx                ; ev_type_ptr
    mov r14, rcx                ; ev_type_len
    mov [rsp + 96], r8d         ; bubbles
    mov [rsp + 104], r9         ; onprop_cstr (or 0)

    test rbx, rbx
    jz .fe_done
    ; Fast-path skip when 0 event listeners and no onprop requested
    cmp dword [rbx + VM_EV_LST_COUNT], 0
    jne .fe_alloc
    test r9, r9
    jz .fe_done
    ; Check if onprop is even set before allocating Event HOBJ
    call .fe_find_onprop
    test eax, eax
    jz .fe_done

.fe_alloc:
    mov dword [rbx + VM_STEPS], 0
    mov dword [rbx + VM_ERROR], 0
    mov dword [rbx + VM_SKIPPING], 0
    mov dword [rbx + VM_RETURNING], 0
    mov dword [rbx + VM_BREAK_FLAG], 0

    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .fe_done
    mov r15d, eax
    mov [rsp + 100], eax
    imul rcx, r15, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_EVENT

    ; ev.type = ev_type
    mov dword [rsp + 24 + VAL_TYPE], JVT_STR
    mov [rsp + 24 + VAL_DATA], r13
    mov [rsp + 24 + VAL_LEN], r14
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_type]
    mov ecx, 4
    lea r8, [rsp + 24]
    call vm_hobj_set

    ; ev.bubbles = bubbles
    mov dword [rsp + 24 + VAL_TYPE], JVT_BOOL
    mov eax, [rsp + 96]
    mov [rsp + 24 + VAL_DATA], rax
    mov qword [rsp + 24 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_bubbles_k]
    mov ecx, 7
    lea r8, [rsp + 24]
    call vm_hobj_set

    ; ev_val = JVT_HOBJ(ev_obj_id)
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r15
    mov qword [rsp + VAL_LEN], 0

    ; Dispatch to addEventListener listeners
    cmp dword [rbx + VM_EV_LST_COUNT], 0
    je .fe_onprop
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rsp
    call es_dispatch_event

.fe_onprop:
    cmp qword [rsp + 104], 0
    je .fe_done
    call .fe_find_onprop
    test eax, eax
    jz .fe_done
    mov dword [rbx + VM_STEPS], 0
    mov dword [rbx + VM_ERROR], 0
    mov dword [rbx + VM_SKIPPING], 0
    mov dword [rbx + VM_RETURNING], 0
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov rdi, rbx
    lea rsi, [rsp + 24]         ; fn_val
    lea rdx, [rsp + 48]         ; this_val
    mov rcx, rsp                ; &ev_val
    mov r8d, 1
    lea r9, [rsp + 72]          ; ret_val
    call js_call_val
    mov rdi, rbx
    call vm_drain_microtasks

.fe_done:
    add rsp, 120
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; Local helper: looks up onprop in [rsp+8+104] for target r12d into [rsp+8+24] & this into [rsp+8+48]
; Returns eax = 1 if callable (JVT_FN or JVT_NATIVE_FN), else 0
.fe_find_onprop:
    cmp r12d, -2
    je .fo_win
    test r12d, r12d
    js .fo_no
    ; O(1) lookup in direct-mapped node expando table without allocating
    cmp r12d, 65536
    jae .fo_no
    mov esi, [rbx + VM_EXPANDOS_OFF + r12*4]
    test esi, esi
    jz .fo_no
    dec esi
    mov dword [rsp + 8 + 48 + VAL_TYPE], JVT_NODE
    mov [rsp + 8 + 48 + VAL_DATA], r12
    mov qword [rsp + 8 + 48 + VAL_LEN], 0
    jmp .fo_get
.fo_win:
    mov esi, [rbx + VM_WINDOW_OBJ]
    mov dword [rsp + 8 + 48 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 8 + 48 + VAL_DATA], rsi
    mov qword [rsp + 8 + 48 + VAL_LEN], 0
.fo_get:
    push rsi
    mov rdi, [rsp + 16 + 104]
    call str_len
    pop rsi
    mov rdi, rbx
    mov rdx, [rsp + 8 + 104]
    mov rcx, rax
    lea r8, [rsp + 8 + 24]
    call vm_hobj_get
    test eax, eax
    jz .fo_no
    mov eax, [rsp + 8 + 24 + VAL_TYPE]
    cmp eax, JVT_FN
    je .fo_yes
    cmp eax, JVT_NATIVE_FN
    je .fo_yes
.fo_no:
    xor eax, eax
    ret
.fo_yes:
    mov eax, 1
    ret

; ============================================================================
; Internal: js_drain_short_timers(rdi=vm, rsi=now_ms, edx=allow_raf) -> eax = count ran
; Fires due timers + fast-forwards short one-shot setTimeout (delay <= 100ms)
; and optionally invokes one pending requestAnimationFrame callback.
; ============================================================================
js_drain_short_timers:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=ts_arg, [24..47]=ret, [48]=allow_raf, [52]=ran, [56]=cutoff_ms, [64..127]=raf_snap_bits (512 bits)
    sub rsp, 136
    mov rbx, rdi
    mov r12, rsi                ; now_ms
    mov [rsp + 48], edx
    mov dword [rsp + 52], 0
    lea rax, [r12 + 350]
    mov [rsp + 56], rax         ; cutoff_ms = now_ms + 350 (covers standard 300ms idle/scheduler timers)

    ; Fast skip if no timer has ever been scheduled
    cmp dword [rbx + VM_NEXT_TMR_ID], 0
    je .dst_done

    ; Pass 1: Fire due/short setTimeout & setInterval timers (skip rAF slots TMR_IS_INTERVAL==2)
    xor r14d, r14d
.dst_tl:
    cmp r14d, VM_MAX_TIMERS
    jae .dst_pass2
    imul rax, r14, TMR_SIZE
    lea r15, [rbx + VM_TIMERS_OFF + rax]
    cmp dword [r15 + TMR_ACTIVE], 0
    je .dst_tn
    cmp dword [r15 + TMR_IS_INTERVAL], 2
    je .dst_tn
    cmp dword [r15 + TMR_IS_INTERVAL], 0
    jne .dst_intv
    ; One-shot setTimeout: fire if due_ms <= now_ms + 350
    mov rax, [rsp + 56]
    cmp rax, [r15 + TMR_DUE_MS]
    jb .dst_tn
    mov dword [r15 + TMR_ACTIVE], 0
    jmp .dst_fire
.dst_intv:
    ; setInterval: only fire if already due (due_ms <= now_ms)
    cmp r12, [r15 + TMR_DUE_MS]
    jb .dst_tn
    mov rax, [r15 + TMR_INTERVAL_MS]
    cmp rax, 1
    jae .dst_irearm
    mov eax, 16
.dst_irearm:
    add rax, r12
    mov [r15 + TMR_DUE_MS], rax
.dst_fire:
    ; Respect bounded overall js_run_scripts deadline so background telemetry timers cannot hang startup
    cmp dword [rel g_js_timed_out], 0
    jne .dst_done
    mov rax, [rel g_js_drain_deadline]
    test rax, rax
    jz .dst_fire_go
    call sys_now_us
    xor edx, edx
    mov ecx, 1000
    div rcx
    cmp rax, [rel g_js_drain_deadline]
    jb .dst_fire_go
    mov dword [rel g_js_timed_out], 1
    jmp .dst_done
.dst_fire_go:
    mov dword [rbx + VM_STEPS], 0
    mov dword [rbx + VM_ERROR], 0
    mov dword [rbx + VM_SKIPPING], 0
    mov dword [rbx + VM_RETURNING], 0
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov rdi, rbx
    mov esi, [r15 + TMR_FN_IDX]
    xor edx, edx
    xor ecx, ecx
    lea r8, [rsp + 24]
    call js_call_fn
    inc dword [rsp + 52]
.dst_tn:
    inc r14d
    jmp .dst_tl

.dst_pass2:
    ; Drain microtasks between timers and requestAnimationFrame (W3C HTML event loop order!)
    mov rdi, rbx
    call vm_drain_microtasks
    add [rsp + 52], eax

    ; Pass 2: Snapshot currently queued rAF callbacks (TMR_IS_INTERVAL==2) and invoke each once
    cmp dword [rsp + 48], 0
    je .dst_done
    lea rdi, [rsp + 64]
    mov esi, 64
    call mem_zero
    xor ecx, ecx
    xor r8d, r8d                ; any_raf = 0
.dst_snap_l:
    cmp ecx, VM_MAX_TIMERS
    jae .dst_snap_done
    imul rax, rcx, TMR_SIZE
    cmp dword [rbx + VM_TIMERS_OFF + rax + TMR_ACTIVE], 0
    je .dst_snap_n
    cmp dword [rbx + VM_TIMERS_OFF + rax + TMR_IS_INTERVAL], 2
    jne .dst_snap_n
    mov edx, ecx
    shr edx, 3
    mov r9d, ecx
    and r9d, 7
    mov r10d, 1
    push rcx
    mov ecx, r9d
    shl r10d, cl
    pop rcx
    or [rsp + 64 + rdx], r10b
    mov r8d, 1
.dst_snap_n:
    inc ecx
    jmp .dst_snap_l
.dst_snap_done:
    test r8d, r8d
    jz .dst_done
    xor r14d, r14d
.dst_rl:
    cmp r14d, VM_MAX_TIMERS
    jae .dst_done
    mov edx, r14d
    shr edx, 3
    mov ecx, r14d
    and ecx, 7
    movzx eax, byte [rsp + 64 + rdx]
    bt eax, ecx
    jnc .dst_rn
    imul rax, r14, TMR_SIZE
    lea r15, [rbx + VM_TIMERS_OFF + rax]
    cmp dword [r15 + TMR_ACTIVE], 0
    je .dst_rn
    cmp dword [rel g_js_timed_out], 0
    jne .dst_done
    mov dword [r15 + TMR_ACTIVE], 0
    mov dword [rbx + VM_STEPS], 0
    mov dword [rbx + VM_ERROR], 0
    mov dword [rbx + VM_SKIPPING], 0
    mov dword [rbx + VM_RETURNING], 0
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov [rsp + VAL_DATA], r12
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [r15 + TMR_FN_IDX]
    mov rdx, rsp
    mov ecx, 1
    lea r8, [rsp + 24]
    call js_call_fn
    inc dword [rsp + 52]
.dst_rn:
    inc r14d
    jmp .dst_rl

.dst_done:
    mov eax, [rsp + 52]
    add rsp, 136
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: js_scan_and_run_scripts(rdi=doc_ptr, esi=max_nodes) -> eax = scripts ran
; Scans 0..limit for unexecuted attached <script> elements (inline, external,
; module). Fires load/error events + .onload/.onerror on external <script src>.
; ============================================================================
js_scan_and_run_scripts:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..31]=attr ptrs/lens, [rsp+32]=is_module, [rsp+36]=ran_count,
    ; [rsp+40..1063]=url_buf (1024B), [rsp+1072..]=HttpResponse (RESP_SIZE)
    sub rsp, RESP_SIZE + 1080
    mov rbx, rdi
    mov r12d, esi               ; max_nodes (-1 = dynamic [rbx + DOC_NODE_COUNT])
    mov dword [rsp + 36], 0
    xor r13d, r13d

.loop:
    cmp dword [rel g_js_timed_out], 0
    jne .done
    mov eax, r12d
    test eax, eax
    jns .have_lim
    mov eax, [rbx + DOC_NODE_COUNT]
.have_lim:
    cmp r13d, eax
    jae .done
    cmp r13d, DOM_MAX_NODES
    jae .done

    ; Skip if already executed (g_script_ran_bits bitmap)
    lea rdx, [rel g_script_ran_bits]
    mov eax, r13d
    shr eax, 3
    mov ecx, r13d
    and ecx, 7
    mov r8d, 1
    shl r8d, cl
    test [rdx + rax], r8b
    jnz .next

    mov rax, [rbx + DOC_NODES_PTR]
    mov rcx, r13
    shl rcx, 7
    cmp dword [rax + rcx + NODE_TYPE], NODE_ELEMENT
    jne .next
    cmp dword [rax + rcx + NODE_TAG_ID], TAG_SCRIPT
    jne .next
    cmp dword [rax + rcx + NODE_PARENT], 0
    jl .next                    ; skip detached createElement('script') until appended

    ; Check type attribute: empty / text/javascript / application/javascript / module
    mov dword [rsp + 32], 0     ; is_module = 0
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_type]
    mov ecx, 4
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .chk_src
    cmp qword [rsp + 8], 0
    je .chk_src
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [rel s_module_type]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jz .chk_js_type
    mov dword [rsp + 32], 1
    jmp .chk_src
.chk_js_type:
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [rel s_text_js]
    mov ecx, 15
    call str_eq_ci
    test eax, eax
    jnz .chk_src
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [rel s_app_js]
    mov ecx, 22
    call str_eq_ci
    test eax, eax
    jnz .chk_src
    ; Non-JS script type (e.g. application/json) -> mark handled & skip
    call .mark_ran
    jmp .next

.chk_src:
    ; External <script src="...">?
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_src]
    mov ecx, 3
    lea r8, [rsp + 16]
    lea r9, [rsp + 24]
    call dom_get_attr
    test eax, eax
    jz .run_children
    cmp qword [rsp + 24], 0
    je .run_children

    call .mark_ran
    inc dword [rsp + 36]
    ; Resolve src URL against DOC_BASE_URL_PTR (Url* struct) and fetch via http_fetch!
    mov rdi, [rbx + DOC_BASE_URL_PTR]
    test rdi, rdi
    jz .src_raw
    mov rsi, [rsp + 16]
    mov rdx, [rsp + 24]
    lea rcx, [rsp + 40]
    mov r8d, URL_MAX_LEN - 1
    call url_resolve
    test rax, rax
    jg .src_fetch
.src_raw:
    mov rax, [rsp + 24]
    cmp rax, URL_MAX_LEN - 1
    jbe .src_cp
    mov eax, URL_MAX_LEN - 1
.src_cp:
    push rax
    lea rdi, [rsp + 8 + 40]
    mov rsi, [rsp + 8 + 16]
    mov rdx, rax
    call mem_copy
    pop rax
    mov byte [rsp + 40 + rax], 0
.src_fetch:
    mov r15, rax                ; resolved url len
    cmp dword [rel g_js_trace], 0
    je .src_no_tr0
    lea rdi, [rel s_tr_ext]
    call vm_tr_cstr
    mov edi, 2
    lea rsi, [rsp + 40]
    mov rdx, r15
    call sys_write_all
.src_no_tr0:
    lea rdi, [rsp + 1072]
    mov esi, RESP_SIZE
    call mem_zero
    lea rdi, [rsp + 40]
    mov rsi, r15
    mov edx, HTTP_GET
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 1072]
    call http_fetch
    test rax, rax
    jns .src_fetched_ok
    cmp dword [rel g_js_trace], 0
    je .src_fire_err
    lea rdi, [rel s_tr_fail]
    call vm_tr_cstr
    jmp .src_fire_err
.src_fetched_ok:
    cmp dword [rsp + 1072 + RESP_STATUS], 400
    jae .src_err_free
    cmp qword [rsp + 1072 + RESP_BODY_PTR], 0
    je .src_err_free
    cmp qword [rsp + 1072 + RESP_BODY_LEN], 33554432
    ja .src_err_free
    cmp dword [rel g_js_trace], 0
    je .src_no_tr1
    mov rdi, [rsp + 1072 + RESP_BODY_LEN]
    call vm_tr_bytes
.src_no_tr1:
    cmp dword [rsp + 32], 0
    jne .src_run_mod
    mov rdi, rbx
    mov rsi, [rsp + 1072 + RESP_BODY_PTR]
    mov rdx, [rsp + 1072 + RESP_BODY_LEN]
    xor ecx, ecx
    xor r8d, r8d
    xor r9d, r9d
    call js_eval
    cmp dword [rel g_js_trace], 0
    je .src_free_ok
    mov rdi, [rbx + DOC_JS_VM_PTR]
    call vm_tr_result
    jmp .src_free_ok
.src_run_mod:
    mov rdi, rbx
    mov rsi, [rsp + 1072 + RESP_BODY_PTR]
    mov rdx, [rsp + 1072 + RESP_BODY_LEN]
    lea rcx, [rsp + 40]
    mov r8, r15
    call js_run_module
    cmp dword [rel g_js_trace], 0
    je .src_free_ok
    mov rdi, [rbx + DOC_JS_VM_PTR]
    call vm_tr_result
.src_free_ok:
    lea rdi, [rsp + 1072]
    call http_response_free
    ; Fire "load" event + .onload handler on the <script> node, then drain microtasks!
    mov rdi, [rbx + DOC_JS_VM_PTR]
    mov esi, r13d
    lea rdx, [rel s_ev_load]
    mov ecx, 4
    xor r8d, r8d
    lea r9, [rel s_onload_k]
    call js_fire_ev_and_prop
    mov rdi, [rbx + DOC_JS_VM_PTR]
    call vm_drain_microtasks
    jmp .next
.src_err_free:
    lea rdi, [rsp + 1072]
    call http_response_free
    cmp dword [rel g_js_trace], 0
    je .src_fire_err
    lea rdi, [rel s_tr_fail]
    call vm_tr_cstr
.src_fire_err:
    mov rdi, [rbx + DOC_JS_VM_PTR]
    mov esi, r13d
    lea rdx, [rel s_ev_error]
    mov ecx, 5
    xor r8d, r8d
    lea r9, [rel s_onerror_k]
    call js_fire_ev_and_prop
    mov rdi, [rbx + DOC_JS_VM_PTR]
    call vm_drain_microtasks
    jmp .next

.run_children:
    mov rax, [rbx + DOC_NODES_PTR]
    mov rcx, r13
    shl rcx, 7
    mov r14d, [rax + rcx + NODE_FIRST_CHILD]
.cloop:
    test r14d, r14d
    js .next
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r14d
    shl rcx, 7
    cmp dword [rax + rcx + NODE_TYPE], NODE_TEXT
    jne .cnext
    mov rsi, [rax + rcx + NODE_TEXT_PTR]
    mov edx, [rax + rcx + NODE_TEXT_LEN]
    test edx, edx
    jz .cnext
    cmp edx, 33554432
    ja .cnext
    call .mark_ran
    inc dword [rsp + 36]
    cmp dword [rel g_js_trace], 0
    je .inl_no_tr0
    push rsi
    push rdx
    lea rdi, [rel s_tr_inl]
    call vm_tr_cstr
    mov edi, r13d
    call vm_tr_num
    mov rdi, [rsp]
    call vm_tr_bytes
    pop rdx
    pop rsi
.inl_no_tr0:
    cmp dword [rsp + 32], 0
    jne .run_inline_mod
    mov rdi, rbx
    xor ecx, ecx
    xor r8d, r8d
    xor r9d, r9d
    call js_eval
    cmp dword [rel g_js_trace], 0
    je .cnext
    mov rdi, [rbx + DOC_JS_VM_PTR]
    call vm_tr_result
    jmp .cnext
.run_inline_mod:
    mov rdi, rbx
    xor ecx, ecx
    xor r8d, r8d
    call js_run_module
    cmp dword [rel g_js_trace], 0
    je .cnext
    mov rdi, [rbx + DOC_JS_VM_PTR]
    call vm_tr_result
.cnext:
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r14d
    shl rcx, 7
    mov r14d, [rax + rcx + NODE_NEXT_SIBLING]
    jmp .cloop

.next:
    inc r13d
    jmp .loop

.done:
    mov eax, [rsp + 36]
    add rsp, RESP_SIZE + 1080
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; Local helper: mark r13d executed in g_script_ran_bits (preserves rsi/rdx)
.mark_ran:
    lea r8, [rel g_script_ran_bits]
    mov eax, r13d
    shr eax, 3
    mov ecx, r13d
    and ecx, 7
    mov r9d, 1
    shl r9d, cl
    or [r8 + rax], r9b
    ret

; ============================================================================
; js_run_scripts(rdi=doc_ptr)
; Full browser script & lifecycle execution:
;   1. Initial document scripts (readyState="loading")
;   2. readyState="interactive" + DOMContentLoaded (document -> window)
;   3. Bounded startup event-loop drain (up to 48 iters / 1500ms):
;      dynamic <script> elements + short timers (<=100ms) + rAF once + microtasks
;   4. readyState="complete" + window load event + post-load dynamic script drain
; ============================================================================
js_run_scripts:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                 ; [rsp+0]=start_ms, [8]=iter, [12]=raf_fired, [16]=activity, [20]=post_iter
    mov rbx, rdi

    cmp qword [rbx + DOC_JS_VM_PTR], 0
    jne .vm_ok
    mov rdi, rbx
    call js_vm_init
    test rax, rax
    js .ret_clean
.vm_ok:
    mov r14, [rbx + DOC_JS_VM_PTR]

    ; Reset executed-script bitmap & readyState = 0 ("loading")
    lea rdi, [rel g_script_ran_bits]
    mov esi, DOM_MAX_NODES / 8
    call mem_zero
    mov dword [r14 + VM_READY_STATE], 0

    ; Arm wall-clock deadline (22s) BEFORE running any page scripts so no JS loop can ever hang!
    mov dword [rel g_js_timed_out], 0
    call sys_now_us
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov [rsp], rax              ; start_ms
    add rax, 32000
    mov [rel g_js_drain_deadline], rax

    ; 1. Run all initial document <script> elements
    mov rdi, rbx
    mov esi, [rbx + DOC_NODE_COUNT]
    call js_scan_and_run_scripts

    ; 2. readyState = "interactive", dispatch readystatechange + DOMContentLoaded (document -> window)
    mov dword [r14 + VM_READY_STATE], 1
    mov rdi, r14
    mov esi, -1
    lea rdx, [rel s_readystatechange]
    mov ecx, 16
    xor r8d, r8d
    xor r9d, r9d
    call js_fire_ev_and_prop
    mov rdi, r14
    mov esi, -1
    lea rdx, [rel s_domcontentloaded]
    mov ecx, 16
    mov r8d, 1
    xor r9d, r9d
    call js_fire_ev_and_prop
    mov rdi, r14
    call vm_drain_microtasks

    ; 3. Bounded startup event-loop drain (reuses the 22s wall-clock deadline armed at start of js_run_scripts)
    mov dword [rsp + 8], 0      ; iter = 0
    mov dword [rsp + 12], 0     ; raf_fired = 0

.drain_loop:
    cmp dword [rsp + 8], 160
    jae .after_drain
    call sys_now_us
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov r15, rax                ; now_ms
    sub rax, [rsp]
    cmp rax, 38000              ; bounded 38s cap for large SPA bundles (exits immediately when idle!)
    jae .after_drain

    mov dword [rsp + 16], 0     ; activity = 0

    ; 3a. Execute any newly appended unexecuted <script> elements
    mov rdi, rbx
    mov esi, -1
    call js_scan_and_run_scripts
    add [rsp + 16], eax

    ; 3b. Fire due/short timers (<= 350ms) + up to 96 pending rAF ticks for multi-frame SPA schedulers
    xor edx, edx
    cmp dword [rsp + 12], 96
    jae .dl_timers
    mov edx, 1
    inc dword [rsp + 12]
.dl_timers:
    mov rdi, r14
    mov rsi, r15
    call js_drain_short_timers
    add [rsp + 16], eax

    ; 3c. Drain microtasks
    mov rdi, r14
    call vm_drain_microtasks
    add [rsp + 16], eax

    ; Stop early if no activity occurred in this iteration
    cmp dword [rsp + 16], 0
    je .after_drain
    inc dword [rsp + 8]
    jmp .drain_loop

.after_drain:
    ; 4. readyState = "complete", dispatch document "readystatechange" + window "load" + window.onload
    mov dword [r14 + VM_READY_STATE], 2
    mov rdi, r14
    mov esi, -1
    lea rdx, [rel s_readystatechange]
    mov ecx, 16
    xor r8d, r8d
    xor r9d, r9d
    call js_fire_ev_and_prop
    mov rdi, r14
    call vm_drain_microtasks
    mov rdi, r14
    mov esi, -2
    lea rdx, [rel s_ev_load]
    mov ecx, 4
    xor r8d, r8d
    lea r9, [rel s_onload_k]
    call js_fire_ev_and_prop
    mov rdi, r14
    call vm_drain_microtasks

    ; 5. Post-load check for any scripts / short timers / rAF scheduled by load handlers
    mov dword [rsp + 20], 0
.post_load:
    cmp dword [rsp + 20], 96
    jae .done
    call sys_now_us
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov r15, rax
    sub rax, [rsp]
    cmp rax, 38000
    jae .done
    mov dword [rsp + 16], 0
    mov rdi, rbx
    mov esi, -1
    call js_scan_and_run_scripts
    add [rsp + 16], eax
    mov edx, 1
.pl_timers:
    mov rdi, r14
    mov rsi, r15
    call js_drain_short_timers
    add [rsp + 16], eax
    mov rdi, r14
    call vm_drain_microtasks
    add [rsp + 16], eax
    cmp dword [rsp + 16], 0
    je .done
    inc dword [rsp + 20]
    jmp .post_load

.done:
    mov qword [rel g_js_drain_deadline], 0
    mov dword [rel g_js_timed_out], 0
    cmp dword [rel g_js_trace], 0
    je .ret_clean
    test r14, r14
    jz .ret_clean
    lea rdi, [rel s_tr_sum]
    call vm_tr_cstr
    mov edi, [rbx + DOC_NODE_COUNT]
    call vm_tr_num
    lea rdi, [rel s_tr_objs]
    call vm_tr_cstr
    mov edi, [r14 + VM_OBJ_COUNT]
    call vm_tr_num
    lea rdi, [rel s_tr_arrs]
    call vm_tr_cstr
    mov edi, [r14 + VM_ARR_COUNT]
    call vm_tr_num
    lea rdi, [rel s_tr_fns]
    call vm_tr_cstr
    mov edi, [r14 + VM_FN_COUNT]
    call vm_tr_num
    lea rdi, [rel s_tr_arena]
    call vm_tr_cstr
    mov edi, [r14 + VM_ARENA_USED]
    call vm_tr_num
    mov byte [rsp + 24], 10
    mov edi, 2
    lea rsi, [rsp + 24]
    mov edx, 1
    call sys_write_all
.ret_clean:
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

vm_tr_cstr:
    push rbx
    mov rbx, rdi
    call str_len
    mov edi, 2
    mov rsi, rbx
    mov rdx, rax
    call sys_write_all
    pop rbx
    ret

vm_tr_num:
    sub rsp, 32
    mov rsi, rsp
    call i64_to_dec
    mov edi, 2
    mov rsi, rsp
    mov rdx, rax
    call sys_write_all
    add rsp, 32
    ret

vm_tr_bytes:
    push rbx
    mov rbx, rdi
    sub rsp, 8
    mov byte [rsp], ' '
    mov byte [rsp + 1], '('
    mov edi, 2
    mov rsi, rsp
    mov edx, 2
    call sys_write_all
    mov rdi, rbx
    call vm_tr_num
    mov byte [rsp], 'B'
    mov byte [rsp + 1], ')'
    mov edi, 2
    mov rsi, rsp
    mov edx, 2
    call sys_write_all
    add rsp, 8
    pop rbx
    ret

vm_tr_result:
    push rbx
    push r12
    sub rsp, 80
    mov rbx, rdi
    test rbx, rbx
    jz .r_done
    mov eax, [rbx + VM_ERROR]
    test eax, eax
    jnz .r_err
    lea rdi, [rel s_tr_ok]
    call vm_tr_cstr
    jmp .r_done
.r_err:
    lea rdi, [rel s_tr_err]
    call vm_tr_cstr
    mov edi, [rbx + VM_ERROR]
    call vm_tr_num
    lea rdi, [rel s_tr_pos]
    call vm_tr_cstr
    mov rdi, [rbx + VM_POS]
    call vm_tr_num
    lea rdi, [rel s_tr_tok]
    call vm_tr_cstr
    mov edi, [rbx + VM_TOK_KIND]
    call vm_tr_num
    lea rdi, [rel s_tr_msg]
    call vm_tr_cstr
    cmp dword [rbx + VM_ERROR], 2
    jne .r_errmsg
    mov rdi, rbx
    lea rsi, [rbx + VM_THROW_VAL]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rax, [rsp + 8]
    cmp rax, 80
    jbe .r_tw
    mov eax, 80
.r_tw:
    mov edi, 2
    mov rsi, [rsp]
    mov rdx, rax
    call sys_write_all
    jmp .r_near
.r_errmsg:
    mov edi, 2
    lea rsi, [rbx + VM_ERR_MSG]
    mov edx, [rbx + VM_ERR_LEN]
    call sys_write_all
.r_near:
    lea rdi, [rel s_tr_near]
    call vm_tr_cstr
    mov rax, [rbx + VM_POS]
    sub rax, 24
    jns .r_n0
    xor eax, eax
.r_n0:
    mov rcx, [rbx + VM_SRC_LEN]
    sub rcx, rax
    jle .r_nend
    cmp rcx, 64
    jbe .r_n1
    mov ecx, 64
.r_n1:
    mov rsi, [rbx + VM_SRC]
    add rsi, rax
    xor edx, edx
.r_san:
    cmp rdx, rcx
    jae .r_sw
    movzx r8d, byte [rsi + rdx]
    cmp r8b, 32
    jae .r_sc
    mov r8b, ' '
.r_sc:
    mov [rsp + 16 + rdx], r8b
    inc rdx
    jmp .r_san
.r_sw:
    mov edi, 2
    lea rsi, [rsp + 16]
    mov rdx, rcx
    call sys_write_all
.r_nend:
    mov byte [rsp], ']'
    mov byte [rsp + 1], 10
    mov edi, 2
    mov rsi, rsp
    mov edx, 2
    call sys_write_all
.r_done:
    add rsp, 80
    pop r12
    pop rbx
    ret

; ============================================================================
; js_trigger_click(rdi=doc_ptr, rsi=node_idx) -> rax = 1 if handler ran, 0 if none
; Dispatches real bubbling W3C click Event (so React 18 / Preact / htmx work!)
; ============================================================================
js_trigger_click:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64
    mov rbx, rdi
    mov r12d, esi
    xor r13d, r13d

    cmp qword [rbx + DOC_JS_VM_PTR], 0
    jne .vm_ready
    mov rdi, rbx
    call js_vm_init
    test rax, rax
    js .done
.vm_ready:
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_onclick]
    mov ecx, 7
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .dispatch_dom_ev
    cmp qword [rsp + 8], 0
    je .dispatch_dom_ev
    mov rdi, rbx
    mov rsi, [rsp]
    mov rdx, [rsp + 8]
    xor ecx, ecx
    xor r8d, r8d
    xor r9d, r9d
    call js_eval
    mov r13d, 1

.dispatch_dom_ev:
    ; Dispatch a real bubbling click Event via es_dispatch_event!
    mov r14, [rbx + DOC_JS_VM_PTR]
    mov dword [r14 + VM_STEPS], 0
    mov dword [r14 + VM_ERROR], 0
    mov dword [r14 + VM_SKIPPING], 0
    mov rdi, r14
    call vm_hobj_new
    test eax, eax
    js .done
    mov r15d, eax
    imul rcx, r15, HOBJ_SIZE
    or dword [r14 + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_EVENT
    mov dword [rsp + 16 + VAL_TYPE], JVT_STR
    lea rax, [rel s_click]
    mov [rsp + 16 + VAL_DATA], rax
    mov qword [rsp + 16 + VAL_LEN], 5
    mov rdi, r14
    mov esi, r15d
    lea rdx, [rel s_type]
    mov ecx, 4
    lea r8, [rsp + 16]
    call vm_hobj_set
    mov dword [rsp + 16 + VAL_TYPE], JVT_BOOL
    mov qword [rsp + 16 + VAL_DATA], 1
    mov rdi, r14
    mov esi, r15d
    lea rdx, [rel s_bubbles_k]
    mov ecx, 7
    lea r8, [rsp + 16]
    call vm_hobj_set
    mov rdi, r14
    mov esi, r15d
    lea rdx, [rel s_cancelable_k]
    mov ecx, 10
    lea r8, [rsp + 16]
    call vm_hobj_set
    mov dword [rsp + 16 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 16 + VAL_DATA], r15
    mov rdi, r14
    mov esi, r12d
    lea rdx, [rsp + 16]
    call es_dispatch_event
    mov r13d, 1

.done:
    mov eax, r13d
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; vm_exec_settimeout(rdi=vm, rsi=pf, rdx=out_val) & vm_exec_raf(rdi=vm, rsi=pf, rdx=out_val)
; Shared by BOTH bare setTimeout/requestAnimationFrame and window.setTimeout/window.rAF!
; ============================================================================
vm_exec_settimeout:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r14, rdx
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_FN
    jne .done
    xor r13, r13                ; delay_ms = 0
    cmp qword [r12 + PF_ARGC], 2
    jb .reg
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    test rax, rax
    js .reg
    mov r13, rax
.reg:
    call sys_now_us
    xor edx, edx
    mov ecx, 1000
    div rcx
    add r13, rax                ; due_ms
    xor ecx, ecx
.find:
    cmp ecx, VM_MAX_TIMERS
    jae .done
    imul rax, rcx, TMR_SIZE
    cmp dword [rbx + VM_TIMERS_OFF + rax + TMR_ACTIVE], 0
    je .claim
    inc ecx
    jmp .find
.claim:
    inc dword [rbx + VM_NEXT_TMR_ID]
    mov r8d, [rbx + VM_NEXT_TMR_ID]
    mov dword [rbx + VM_TIMERS_OFF + rax + TMR_ACTIVE], 1
    mov edx, [r12 + PF_ARGS + VAL_DATA]
    mov [rbx + VM_TIMERS_OFF + rax + TMR_FN_IDX], edx
    mov [rbx + VM_TIMERS_OFF + rax + TMR_DUE_MS], r13
    mov qword [rbx + VM_TIMERS_OFF + rax + TMR_INTERVAL_MS], 0
    mov [rbx + VM_TIMERS_OFF + rax + TMR_ID], r8d
    mov dword [rbx + VM_TIMERS_OFF + rax + TMR_IS_INTERVAL], 0
    mov dword [r14 + VAL_TYPE], JVT_INT
    mov [r14 + VAL_DATA], r8
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

vm_exec_raf:
    push rbx
    push r12
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r14, rdx
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_FN
    jne .done
    ; Store every rAF in VM_TIMERS_OFF with TMR_IS_INTERVAL=2 so multiple rAFs never
    ; collide and cancelAnimationFrame(id) cancels ONLY the exact matching id!
    call sys_now_us
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov r9, rax
    xor ecx, ecx
.find:
    cmp ecx, VM_MAX_TIMERS
    jae .done
    imul rax, rcx, TMR_SIZE
    cmp dword [rbx + VM_TIMERS_OFF + rax + TMR_ACTIVE], 0
    je .claim
    inc ecx
    jmp .find
.claim:
    inc dword [rbx + VM_NEXT_TMR_ID]
    mov r8d, [rbx + VM_NEXT_TMR_ID]
    mov dword [rbx + VM_TIMERS_OFF + rax + TMR_ACTIVE], 1
    mov edx, [r12 + PF_ARGS + VAL_DATA]
    mov [rbx + VM_TIMERS_OFF + rax + TMR_FN_IDX], edx
    mov [rbx + VM_TIMERS_OFF + rax + TMR_DUE_MS], r9
    mov qword [rbx + VM_TIMERS_OFF + rax + TMR_INTERVAL_MS], 0
    mov [rbx + VM_TIMERS_OFF + rax + TMR_ID], r8d
    mov dword [rbx + VM_TIMERS_OFF + rax + TMR_IS_INTERVAL], 2
    mov dword [r14 + VAL_TYPE], JVT_INT
    mov [r14 + VAL_DATA], r8
.done:
    pop r14
    pop r12
    pop rbx
    ret

; vm_scope_clone(rdi=vm, esi=src_scope_id, edx=parent_scope_id) -> eax=new_scope_id
; Clones all JsVars from src_scope into a fresh scope (ES6 per-iteration `for (let ...)`).
vm_scope_clone:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12d, esi               ; src_id
    mov r13d, edx               ; parent_id
    mov rdi, rbx
    mov esi, r13d
    xor edx, edx
    call vm_scope_new
    mov r14d, eax               ; dst_id
    cmp r14d, r13d
    je .done                    ; OOM fallback
    movsxd rcx, r12d
    shl rcx, 5
    mov edx, [rbx + VM_SCOPES_OFF + rcx + SCP_COUNT]
    test edx, edx
    jz .done
    mov rsi, [rbx + VM_SCOPES_OFF + rcx + SCP_VARS_PTR]
    test rsi, rsi
    jz .done
    ; Ensure dst has enough capacity
    movsxd rax, r14d
    shl rax, 5
    cmp edx, [rbx + VM_SCOPES_OFF + rax + SCP_CAP]
    jbe .cp_vars
    push rsi
    push rdx
    mov rdi, rbx
    mov esi, edx
    shl rsi, 6                  ; * VAR_SIZE (64)
    call vm_arena_alloc
    pop rdx
    pop rsi
    test rax, rax
    jz .done
    movsxd rcx, r14d
    shl rcx, 5
    mov [rbx + VM_SCOPES_OFF + rcx + SCP_VARS_PTR], rax
    mov [rbx + VM_SCOPES_OFF + rcx + SCP_CAP], edx
.cp_vars:
    movsxd rcx, r14d
    shl rcx, 5
    mov [rbx + VM_SCOPES_OFF + rcx + SCP_COUNT], edx
    mov rdi, [rbx + VM_SCOPES_OFF + rcx + SCP_VARS_PTR]
    shl rdx, 6                  ; * 64 bytes per JsVar
    call mem_copy
.done:
    mov eax, r14d
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; js_has_raf(rdi=doc_ptr) -> rax = 1 if rAF queued or active timer pending
; ============================================================================
js_has_raf:
    test rdi, rdi
    jz .no
    mov rdx, [rdi + DOC_JS_VM_PTR]
    test rdx, rdx
    jz .no
    cmp dword [rdx + VM_RAF_FN], 0
    jge .yes
    xor ecx, ecx
.tl:
    cmp ecx, VM_MAX_TIMERS
    jae .chk_ws_open
    imul rax, rcx, TMR_SIZE
    cmp dword [rdx + VM_TIMERS_OFF + rax + TMR_ACTIVE], 0
    jne .yes
    inc ecx
    jmp .tl
.chk_ws_open:
    cmp dword [rel g_rtc_peer_count], 0
    jne .yes
    mov rdi, rdx
    call vm_ws_has_open
    ret
.yes:
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

; ============================================================================
; js_tick_timers(rdi=doc_ptr, rsi=now_ms) -> rax = 1 if any timer/rAF ran
; ============================================================================
js_tick_timers:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64                 ; [rsp..23]=ts_arg, [rsp+24..47]=dummy_ret
    xor r13d, r13d              ; ran = 0
    test rdi, rdi
    jz .done
    mov rbx, [rdi + DOC_JS_VM_PTR]
    test rbx, rbx
    jz .done
    mov r12, rsi                ; now_ms

    cmp dword [rel g_rtc_peer_count], 0
    je .after_rtc_tick
    mov rdi, rbx
    call es_rtc_poll_all
    mov r13d, 1
.after_rtc_tick:

    mov rdi, rbx
    call vm_maybe_gc

    ; 1. Fire any due setTimeout / setInterval timers
    xor r14d, r14d
.tmr_l:
    cmp r14d, VM_MAX_TIMERS
    jae .chk_raf
    imul rax, r14, TMR_SIZE
    lea r15, [rbx + VM_TIMERS_OFF + rax]
    cmp dword [r15 + TMR_ACTIVE], 0
    je .tmr_n
    cmp dword [r15 + TMR_IS_INTERVAL], 2
    je .tmr_raf_slot
    cmp r12, [r15 + TMR_DUE_MS]
    jb .tmr_n
    cmp dword [r15 + TMR_IS_INTERVAL], 0
    jne .tmr_rearm
    mov dword [r15 + TMR_ACTIVE], 0
    jmp .tmr_fire
.tmr_raf_slot:
    mov dword [r15 + TMR_ACTIVE], 0
    mov dword [rbx + VM_STEPS], 0
    mov dword [rbx + VM_ERROR], 0
    mov dword [rbx + VM_SKIPPING], 0
    mov dword [rbx + VM_RETURNING], 0
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov [rsp + VAL_DATA], r12
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [r15 + TMR_FN_IDX]
    mov rdx, rsp
    mov ecx, 1
    lea r8, [rsp + 24]
    call js_call_fn
    mov r13d, 1
    jmp .tmr_n
.tmr_rearm:
    mov rax, r12
    add rax, [r15 + TMR_INTERVAL_MS]
    mov [r15 + TMR_DUE_MS], rax
.tmr_fire:
    mov dword [rbx + VM_STEPS], 0
    mov dword [rbx + VM_ERROR], 0
    mov dword [rbx + VM_SKIPPING], 0
    mov dword [rbx + VM_RETURNING], 0
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov rdi, rbx
    mov esi, [r15 + TMR_FN_IDX]
    xor edx, edx
    xor ecx, ecx
    lea r8, [rsp + 24]
    call js_call_fn
    mov r13d, 1
.tmr_n:
    inc r14d
    jmp .tmr_l

.chk_raf:
    mov r14d, [rbx + VM_RAF_FN]
    test r14d, r14d
    js .done
    ; Clear slot BEFORE invoking so callback can re-schedule next frame!
    mov dword [rbx + VM_RAF_FN], -1
    mov dword [rbx + VM_STEPS], 0
    mov dword [rbx + VM_ERROR], 0
    mov dword [rbx + VM_SKIPPING], 0
    mov dword [rbx + VM_RETURNING], 0
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov [rsp + VAL_DATA], r12
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    mov rdx, rsp
    mov ecx, 1
    lea r8, [rsp + 24]
    call js_call_fn
    mov r13d, 1

.done:
    ; Drain any microtasks & poll any open WebSockets owned by this VM
    test rbx, rbx
    jz .ret_tick
    mov rdi, rbx
    call vm_drain_microtasks
    mov rdi, rbx
    call vm_ws_poll_all
    or r13d, eax
.ret_tick:
    mov eax, r13d
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; js_dispatch_key(rdi=doc_ptr, rsi=key_u32, rdx=is_down) -> rax = 1 if any listener ran
; Maps key_u32 to standard DOM KeyboardEvent { key: "ArrowUp"|..., keyCode }
; ============================================================================
js_dispatch_key:
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=ev_arg, [rsp+24..47]=tmp_val, [rsp+48..71]=dummy_ret, [rsp+72]=char_buf
    sub rsp, 80
    xor r15d, r15d              ; ran = 0
    test rdi, rdi
    jz .done
    mov rbx, [rdi + DOC_JS_VM_PTR]
    test rbx, rbx
    jz .done
    cmp dword [rbx + VM_KEY_LST_CNT], 0
    je .done

    mov r12d, esi               ; key_u32
    mov r13d, 2                 ; target type = keyup (2)
    test edx, edx
    jz .map_key
    mov r13d, 1                 ; keydown (1)

.map_key:
    ; Map key_u32 -> (r8=str_ptr, r9=str_len)
    cmp r12d, UIKEY_UP
    je .ku
    cmp r12d, UIKEY_DOWN
    je .kd
    cmp r12d, UIKEY_LEFT
    je .kl
    cmp r12d, UIKEY_RIGHT
    je .kr
    cmp r12d, UIKEY_ENTER
    je .kent
    cmp r12d, UIKEY_ESCAPE
    je .kesc
    cmp r12d, UIKEY_BACKSPACE
    je .kbs
    cmp r12d, UIKEY_TAB
    je .ktab
    cmp r12d, 0x20
    jb .done
    cmp r12d, 0x7E
    ja .done
    mov [rsp + 72], r12b
    mov byte [rsp + 73], 0
    mov rdi, rbx
    lea rsi, [rsp + 72]
    mov edx, 1
    call vm_arena_strdup
    mov r8, rax
    mov r9d, 1
    jmp .prep_ev
.ku:   lea r8, [rel s_k_up]
       mov r9d, 7
       jmp .prep_ev
.kd:   lea r8, [rel s_k_down]
       mov r9d, 9
       jmp .prep_ev
.kl:   lea r8, [rel s_k_left]
       mov r9d, 9
       jmp .prep_ev
.kr:   lea r8, [rel s_k_right]
       mov r9d, 10
       jmp .prep_ev
.kent: lea r8, [rel s_k_enter]
       mov r9d, 5
       jmp .prep_ev
.kesc: lea r8, [rel s_k_esc]
       mov r9d, 6
       jmp .prep_ev
.kbs:  lea r8, [rel s_k_bs]
       mov r9d, 9
       jmp .prep_ev
.ktab: lea r8, [rel s_k_tab]
       mov r9d, 3

.prep_ev:
    ; Reuse a single event HOBJ slot across keypresses (zero slot leak!)
    mov eax, [rbx + VM_KEY_EV_OBJ]
    test eax, eax
    jns .have_ev
    push r8
    push r9
    mov rdi, rbx
    call vm_hobj_new
    pop r9
    pop r8
    test eax, eax
    js .done
    mov [rbx + VM_KEY_EV_OBJ], eax
.have_ev:
    mov r14d, eax               ; ev_obj_id
    ; Set .key
    mov dword [rsp + 24 + VAL_TYPE], JVT_STR
    mov [rsp + 24 + VAL_DATA], r8
    mov [rsp + 24 + VAL_LEN], r9
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_key]
    mov ecx, 3
    lea r8, [rsp + 24]
    call vm_hobj_set
    ; Set .keyCode
    mov dword [rsp + 24 + VAL_TYPE], JVT_INT
    mov [rsp + 24 + VAL_DATA], r12
    mov qword [rsp + 24 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_keyCode]
    mov ecx, 7
    lea r8, [rsp + 24]
    call vm_hobj_set

    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r14
    mov qword [rsp + VAL_LEN], 0

    xor r14d, r14d
.kl_l:
    cmp r14d, [rbx + VM_KEY_LST_CNT]
    jae .done
    lea rcx, [rbx + VM_KEY_LSTS_OFF + r14 * 8]
    cmp [rcx + KLST_TYPE], r13d
    jne .kl_n
    mov dword [rbx + VM_STEPS], 0
    mov dword [rbx + VM_ERROR], 0
    mov dword [rbx + VM_SKIPPING], 0
    mov dword [rbx + VM_RETURNING], 0
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov rdi, rbx
    mov esi, [rcx + KLST_FN_IDX]
    mov rdx, rsp
    mov ecx, 1
    lea r8, [rsp + 48]
    call js_call_fn
    mov r15d, 1
.kl_n:
    inc r14d
    jmp .kl_l

.done:
    mov eax, r15d
    add rsp, 80
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Phase 4 Web APIs: document.cookie, localStorage, WebSocket, WebGL, Web Audio
; ============================================================================

; ----------------------------------------------------------------------------
; vm_get_cookie_host(rdi=vm, rsi=out_host_ptr, rdx=out_host_len)
; Extracts host from DOC_BASE_URL_PTR (Url*), falling back to "localhost".
; ----------------------------------------------------------------------------
vm_get_cookie_host:
    mov rax, [rdi + VM_DOC]
    test rax, rax
    jz .def
    mov rcx, [rax + DOC_BASE_URL_PTR]
    test rcx, rcx
    jz .def
    mov eax, [rcx + URL_HOST_LEN]
    test eax, eax
    jz .def
    lea r8, [rcx + URL_HOST]
    mov [rsi], r8
    mov [rdx], rax
    ret
.def:
    lea r8, [rel s_localhost]
    mov [rsi], r8
    mov qword [rdx], 9
    ret

; ----------------------------------------------------------------------------
; localStorage Helpers (64-entry in-memory KV store in .bss)
; ----------------------------------------------------------------------------
vm_ls_get_length:
    lea rcx, [rel g_local_storage]
    xor eax, eax
    xor edx, edx
.l:
    cmp edx, LS_MAX_ENTRIES
    jae .d
    cmp dword [rcx + LS_ACTIVE], 0
    je .n
    inc eax
.n:
    add rcx, LS_ENTRY_SIZE
    inc edx
    jmp .l
.d:
    ret

; vm_ls_find(rdi=key_ptr, rsi=key_len) -> rax = entry_ptr or 0
vm_ls_find:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13, rsi
    lea rbx, [rel g_local_storage]
    xor r14d, r14d
.l:
    cmp r14d, LS_MAX_ENTRIES
    jae .miss
    cmp dword [rbx + LS_ACTIVE], 0
    je .n
    cmp [rbx + LS_KEY_LEN], r13d
    jne .n
    lea rdi, [rbx + LS_KEY]
    mov rsi, r13
    mov rdx, r12
    mov rcx, r13
    call str_eq
    test eax, eax
    jnz .hit
.n:
    add rbx, LS_ENTRY_SIZE
    inc r14d
    jmp .l
.hit:
    mov rax, rbx
    jmp .ret
.miss:
    xor eax, eax
.ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_exec_localstorage(rdi=vm, rsi=pf, rdx=out_val)
vm_exec_localstorage:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                 ; [0]=kptr, [8]=klen, [16]=vptr, [24]=vlen
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, [r12 + PF_MPTR]
    mov r15, [r12 + PF_MLEN]

    ; localStorage.clear()
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_clear]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .chk_get
    lea rdi, [rel g_local_storage]
    mov esi, LS_MAX_ENTRIES * LS_ENTRY_SIZE
    call mem_zero
    jmp .done

.chk_get:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_getItem]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .chk_set
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 0]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [rsp + 0]
    mov rsi, [rsp + 8]
    call vm_ls_find
    test rax, rax
    jz .done
    mov r14, rax
    mov edx, [r14 + LS_VAL_LEN]
    push rdx
    mov rdi, rbx
    lea rsi, [r14 + LS_VAL]
    call vm_arena_strdup
    pop rcx
    test rax, rax
    jz .done
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], rcx
    jmp .done

.chk_set:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_setItem]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .chk_rem
    cmp qword [r12 + PF_ARGC], 2
    jb .done
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 0]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp + 16]
    lea rcx, [rsp + 24]
    call val_to_str
    cmp qword [rsp + 8], 63
    jbe .kl_ok
    mov qword [rsp + 8], 63
.kl_ok:
    cmp qword [rsp + 24], 239
    jbe .vl_ok
    mov qword [rsp + 24], 239
.vl_ok:
    mov rdi, [rsp + 0]
    mov rsi, [rsp + 8]
    call vm_ls_find
    test rax, rax
    jnz .ls_write
    ; Find first free slot
    lea rax, [rel g_local_storage]
    xor ecx, ecx
.ls_free:
    cmp ecx, LS_MAX_ENTRIES
    jae .done
    cmp dword [rax + LS_ACTIVE], 0
    je .ls_write
    add rax, LS_ENTRY_SIZE
    inc ecx
    jmp .ls_free
.ls_write:
    mov r14, rax
    mov dword [r14 + LS_ACTIVE], 1
    mov ecx, [rsp + 8]
    mov [r14 + LS_KEY_LEN], ecx
    lea rdi, [r14 + LS_KEY]
    mov rsi, [rsp + 0]
    mov rdx, [rsp + 8]
    call mem_copy
    mov rcx, [rsp + 8]
    mov byte [r14 + LS_KEY + rcx], 0
    mov ecx, [rsp + 24]
    mov [r14 + LS_VAL_LEN], ecx
    lea rdi, [r14 + LS_VAL]
    mov rsi, [rsp + 16]
    mov rdx, [rsp + 24]
    call mem_copy
    mov rcx, [rsp + 24]
    mov byte [r14 + LS_VAL + rcx], 0
    jmp .done

.chk_rem:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_removeItem]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .done
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 0]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [rsp + 0]
    mov rsi, [rsp + 8]
    call vm_ls_find
    test rax, rax
    jz .done
    mov dword [rax + LS_ACTIVE], 0

.done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; RFC 6455 WebSocket Client (ws:// over TCP & wss:// over TLS 1.3)
; ============================================================================

; vm_ws_slot_ptr(edi=slot_idx) -> rax = slot* or 0
vm_ws_slot_ptr:
    cmp edi, WS_MAX_SLOTS
    jae .bad
    mov eax, edi
    shl rax, 9                  ; * 512
    lea rcx, [rel g_ws_slots]
    add rax, rcx
    ret
.bad:
    xor eax, eax
    ret

; vm_ws_raw_write(rdi=slot, rsi=buf, rdx=len) -> rax
vm_ws_raw_write:
    cmp dword [rdi + WS_IS_TLS], 0
    jne .tls
    mov edi, [rdi + WS_FD]
    jmp sys_write_all
.tls:
    lea rdi, [rdi + WS_TLS_OFF]
    jmp tls_write

; vm_ws_raw_read(rdi=slot, rsi=buf, rdx=cap) -> rax
vm_ws_raw_read:
    cmp dword [rdi + WS_IS_TLS], 0
    jne .tls
    mov edi, [rdi + WS_FD]
    jmp sys_read
.tls:
    lea rdi, [rdi + WS_TLS_OFF]
    jmp tls_read

; vm_ws_read_exact(rdi=slot, rsi=buf, rdx=len) -> rax (len or <=0 on err/EOF)
vm_ws_read_exact:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    xor r14, r14
.l:
    test r13, r13
    jz .ok
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call vm_ws_raw_read
    cmp rax, -EINTR
    je .l
    test rax, rax
    jle .err
    add r12, rax
    sub r13, rax
    add r14, rax
    jmp .l
.ok:
    mov rax, r14
    jmp .ret
.err:
    xor eax, eax
.ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_ws_send_frame(rdi=slot, esi=opcode, rdx=payload, rcx=len) -> rax (0 ok, -1 err)
vm_ws_send_frame:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 4128               ; frame buffer (up to 4096 payload + 16 header + 4 mask)
    mov rbx, rdi
    mov r12d, esi               ; opcode
    mov r13, rdx                ; payload
    mov r14, rcx                ; len
    cmp dword [rbx + WS_STATE], 1
    jne .err
    cmp r14, 4096
    jbe .len_ok
    mov r14, 4096
.len_ok:
    ; Generate 4-byte random masking key at [rsp + 4112]
    lea rdi, [rsp + 4112]
    mov esi, 4
    xor edx, edx
    call sys_getrandom

    ; Build RFC 6455 masked client header
    mov eax, r12d
    or eax, 0x80                ; FIN=1
    mov [rsp], al
    mov r15d, 2                 ; hdr_len
    cmp r14, 126
    jae .ext16
    mov eax, r14d
    or eax, 0x80                ; MASK=1
    mov [rsp + 1], al
    jmp .put_mask
.ext16:
    mov byte [rsp + 1], 0xFE    ; MASK=1 | 126
    mov eax, r14d
    mov [rsp + 2], ah
    mov [rsp + 3], al
    mov r15d, 4
.put_mask:
    mov eax, [rsp + 4112]
    mov [rsp + r15], eax
    add r15d, 4

    ; Mask payload bytes with 4-byte key
    lea rdi, [rsp + r15]
    xor ecx, ecx
.mask_l:
    cmp rcx, r14
    jae .send_it
    mov al, [r13 + rcx]
    mov edx, ecx
    and edx, 3
    xor al, [rsp + 4112 + rdx]
    mov [rdi + rcx], al
    inc rcx
    jmp .mask_l

.send_it:
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [r15 + r14]
    call vm_ws_raw_write
    test rax, rax
    js .err
    xor eax, eax
    jmp .ret
.err:
    mov rax, -1
.ret:
    add rsp, 4128
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; vm_ws_close_slot(rdi=slot)
vm_ws_close_slot:
    test rdi, rdi
    jz .ret
    push rbx
    mov rbx, rdi
    cmp dword [rbx + WS_STATE], 1
    jne .do_close
    mov rdi, rbx
    mov esi, 0x08               ; Close frame
    lea rdx, [rel s_sp]
    xor ecx, ecx
    call vm_ws_send_frame
.do_close:
    mov dword [rbx + WS_STATE], 3
    cmp dword [rbx + WS_IS_TLS], 0
    je .close_fd
    lea rdi, [rbx + WS_TLS_OFF]
    call tls_close
    mov dword [rbx + WS_IS_TLS], 0
.close_fd:
    mov edi, [rbx + WS_FD]
    test edi, edi
    js .done
    call sys_close
    mov dword [rbx + WS_FD], -1
.done:
    pop rbx
.ret:
    ret

; vm_ws_close_all(rdi=vm)
vm_ws_close_all:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    lea r12, [rel g_ws_slots]
    xor r13d, r13d
.l:
    cmp r13d, WS_MAX_SLOTS
    jae .d
    cmp [r12 + WS_VM_PTR], rbx
    jne .n
    mov rdi, r12
    call vm_ws_close_slot
    mov qword [r12 + WS_VM_PTR], 0
.n:
    add r12, WS_SLOT_SIZE
    inc r13d
    jmp .l
.d:
    pop r13
    pop r12
    pop rbx
    ret

; vm_ws_has_open(rdi=vm) -> eax (1 if any open WS slot owned by vm)
vm_ws_has_open:
    lea rcx, [rel g_ws_slots]
    xor edx, edx
.l:
    cmp edx, WS_MAX_SLOTS
    jae .no
    cmp [rcx + WS_VM_PTR], rdi
    jne .n
    cmp dword [rcx + WS_STATE], 1
    je .yes
.n:
    add rcx, WS_SLOT_SIZE
    inc edx
    jmp .l
.yes:
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

; vm_ws_poll_slot(rdi=vm, esi=slot_idx, edx=timeout_ms) -> eax (1 if callback ran)
vm_ws_poll_slot:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; Stack: [rsp..4095]=payload_buf, [4096..4119]=ev_val, [4120..4143]=tmp_val,
    ;        [4144..4167]=ret_val, [4168..4175]=pollfd, [4176..4191]=hdr_tmp
    sub rsp, 4208
    mov rbx, rdi                ; vm
    mov r13d, edx               ; timeout_ms
    xor r15d, r15d              ; ran = 0

    mov edi, esi
    call vm_ws_slot_ptr
    test rax, rax
    jz .done
    mov r12, rax                ; slot*
    cmp dword [r12 + WS_STATE], 1
    jne .done

    ; Fire deferred onopen callback once if registered
    cmp dword [r12 + WS_OPEN_FIRED], 0
    jne .chk_readable
    mov eax, [r12 + WS_ONOPEN_FN]
    test eax, eax
    js .chk_readable
    mov dword [r12 + WS_OPEN_FIRED], 1
    mov dword [rbx + VM_STEPS], 0
    mov dword [rbx + VM_ERROR], 0
    mov dword [rbx + VM_SKIPPING], 0
    mov dword [rbx + VM_RETURNING], 0
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov rdi, rbx
    mov esi, eax
    xor edx, edx
    xor ecx, ecx
    lea r8, [rsp + 4144]
    call js_call_fn
    mov r15d, 1

.chk_readable:
    cmp dword [r12 + WS_STATE], 1
    jne .done
    ; If TLS already has buffered plaintext, skip poll
    cmp dword [r12 + WS_IS_TLS], 0
    je .do_poll
    cmp dword [r12 + WS_TLS_OFF + TLS_PT_LEN], 0
    ja .read_hdr
.do_poll:
    mov eax, [r12 + WS_FD]
    test eax, eax
    js .done
    mov [rsp + 4168], eax       ; pfd.fd
    mov word [rsp + 4172], POLLIN
    mov word [rsp + 4174], 0
    lea rdi, [rsp + 4168]
    mov esi, 1
    mov edx, r13d
    call sys_poll
    cmp rax, 1
    jl .done
    test word [rsp + 4174], POLLIN
    jz .chk_hup

.read_hdr:
    ; Read 2-byte RFC 6455 frame header
    mov rdi, r12
    lea rsi, [rsp + 4176]
    mov edx, 2
    call vm_ws_read_exact
    cmp rax, 2
    jne .closed_peer

    movzx r13d, byte [rsp + 4176] ; b0 (opcode = low 4 bits)
    and r13d, 0x0F
    movzx eax, byte [rsp + 4177]  ; b1
    mov r14d, eax
    and r14d, 0x7F                ; payload len
    and eax, 0x80                 ; masked flag
    mov [rsp + 4188], eax

    cmp r14d, 126
    jb .chk_mask
    je .len16
    ; 64-bit length
    mov rdi, r12
    lea rsi, [rsp + 4178]
    mov edx, 8
    call vm_ws_read_exact
    cmp rax, 8
    jne .closed_peer
    mov eax, [rsp + 4182]
    bswap eax
    mov r14d, eax
    jmp .chk_mask
.len16:
    mov rdi, r12
    lea rsi, [rsp + 4178]
    mov edx, 2
    call vm_ws_read_exact
    cmp rax, 2
    jne .closed_peer
    movzx eax, byte [rsp + 4178]
    shl eax, 8
    movzx ecx, byte [rsp + 4179]
    or eax, ecx
    mov r14d, eax

.chk_mask:
    cmp dword [rsp + 4188], 0
    je .read_payload
    mov rdi, r12
    lea rsi, [rsp + 4180]
    mov edx, 4
    call vm_ws_read_exact
    cmp rax, 4
    jne .closed_peer

.read_payload:
    cmp r14d, 4095
    jbe .pl_ok
    mov r14d, 4095
.pl_ok:
    test r14d, r14d
    jz .handle_op
    mov rdi, r12
    mov rsi, rsp
    mov edx, r14d
    call vm_ws_read_exact
    cmp eax, r14d
    jne .closed_peer
    mov byte [rsp + r14], 0

    cmp dword [rsp + 4188], 0
    je .handle_op
    xor ecx, ecx
.unmask:
    cmp ecx, r14d
    jae .handle_op
    mov edx, ecx
    and edx, 3
    mov al, [rsp + 4180 + rdx]
    xor [rsp + rcx], al
    inc ecx
    jmp .unmask

.handle_op:
    cmp r13d, 0x08              ; Close frame
    je .closed_peer
    cmp r13d, 0x09              ; Ping -> reply Pong
    je .do_pong
    cmp r13d, 0x01              ; Text
    je .do_msg
    cmp r13d, 0x02              ; Binary
    je .do_msg
    jmp .done

.do_pong:
    mov rdi, r12
    mov esi, 0x0A
    mov rdx, rsp
    mov ecx, r14d
    call vm_ws_send_frame
    jmp .done

.do_msg:
    mov eax, [r12 + WS_ONMSG_FN]
    test eax, eax
    js .done
    push rax
    mov rdi, rbx
    mov rsi, rsp
    add rsi, 8                  ; payload_buf
    mov rdx, r14
    call vm_arena_strdup
    mov [rsp + 8 + 4120 + VAL_DATA], rax
    mov dword [rsp + 8 + 4120 + VAL_TYPE], JVT_STR
    mov [rsp + 8 + 4120 + VAL_LEN], r14
    mov rdi, rbx
    call vm_hobj_new
    pop rcx                     ; fn_idx
    test eax, eax
    js .done
    push rcx
    push rax
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_data]
    mov ecx, 4
    lea r8, [rsp + 16 + 4120]
    call vm_hobj_set
    pop rax                     ; ev_obj_id
    pop rcx                     ; fn_idx
    mov dword [rsp + 4096 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 4096 + VAL_DATA], rax
    mov qword [rsp + 4096 + VAL_LEN], 0
    mov dword [rbx + VM_STEPS], 0
    mov dword [rbx + VM_ERROR], 0
    mov dword [rbx + VM_SKIPPING], 0
    mov dword [rbx + VM_RETURNING], 0
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov rdi, rbx
    mov esi, ecx
    lea rdx, [rsp + 4096]
    mov ecx, 1
    lea r8, [rsp + 4144]
    call js_call_fn
    mov r15d, 1
    jmp .done

.chk_hup:
    test word [rsp + 4174], POLLHUP | POLLERR
    jz .done
.closed_peer:
    mov rdi, r12
    call vm_ws_close_slot
    mov eax, [r12 + WS_ONCLOSE_FN]
    test eax, eax
    js .done
    mov dword [rbx + VM_STEPS], 0
    mov dword [rbx + VM_ERROR], 0
    mov dword [rbx + VM_SKIPPING], 0
    mov dword [rbx + VM_RETURNING], 0
    mov dword [rbx + VM_BREAK_FLAG], 0
    mov rdi, rbx
    mov esi, eax
    xor edx, edx
    xor ecx, ecx
    lea r8, [rsp + 4144]
    call js_call_fn
    mov r15d, 1

.done:
    mov eax, r15d
    add rsp, 4208
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; vm_ws_poll_all(rdi=vm) -> eax (1 if any WS callback ran)
vm_ws_poll_all:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    xor r12d, r12d
    xor r13d, r13d
.l:
    cmp r12d, WS_MAX_SLOTS
    jae .d
    mov edi, r12d
    call vm_ws_slot_ptr
    cmp [rax + WS_VM_PTR], rbx
    jne .n
    cmp dword [rax + WS_STATE], 1
    jne .n
    mov rdi, rbx
    mov esi, r12d
    xor edx, edx                ; non-blocking 0ms poll
    call vm_ws_poll_slot
    or r13d, eax
.n:
    inc r12d
    jmp .l
.d:
    mov eax, r13d
    pop r13
    pop r12
    pop rbx
    ret

; vm_ws_get_prop(rdi=vm, esi=slot_idx, rdx=name_ptr, rcx=name_len, r8=out_val)
vm_ws_get_prop:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov r14, rcx
    mov r15, r8

    mov dword [rbx + VM_LAST_LV + LV_KIND], LV_WS_PROP
    mov [rbx + VM_LAST_LV + LV_NODE_IDX], r12d
    mov [rbx + VM_LAST_LV + LV_NAME_PTR], r13
    mov [rbx + VM_LAST_LV + LV_NAME_LEN], r14

    cmp dword [rbx + VM_SKIPPING], 0
    jne .done

    mov edi, r12d
    call vm_ws_slot_ptr
    test rax, rax
    jz .done
    mov r12, rax

    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_readyState]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .done
    mov dword [r15 + VAL_TYPE], JVT_INT
    mov eax, [r12 + WS_STATE]
    mov [r15 + VAL_DATA], rax
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_ws_set_prop(rdi=vm, esi=slot_idx, rdx=name_ptr, rcx=name_len, r8=val_ptr)
vm_ws_set_prop:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    mov r13, rdx
    mov r14, rcx
    mov r15, r8
    mov edi, esi
    call vm_ws_slot_ptr
    test rax, rax
    jz .done
    mov r12, rax

    mov eax, -1
    cmp dword [r15 + VAL_TYPE], JVT_FN
    jne .have_fn
    mov eax, [r15 + VAL_DATA]
.have_fn:
    mov [rsp], eax

    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_onmessage]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .chk_open
    mov eax, [rsp]
    mov [r12 + WS_ONMSG_FN], eax
    jmp .done

.chk_open:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_onopen]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .chk_close
    mov eax, [rsp]
    mov [r12 + WS_ONOPEN_FN], eax
    ; If already OPEN and not yet fired, invoke onopen immediately!
    cmp dword [r12 + WS_STATE], 1
    jne .done
    cmp dword [r12 + WS_OPEN_FIRED], 0
    jne .done
    test eax, eax
    js .done
    mov dword [r12 + WS_OPEN_FIRED], 1
    mov rdi, rbx
    mov esi, eax
    xor edx, edx
    xor ecx, ecx
    lea r8, [rsp + 8]
    call js_call_fn
    jmp .done

.chk_close:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_onclose]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .done
    mov eax, [rsp]
    mov [r12 + WS_ONCLOSE_FN], eax
.done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_exec_ws_ctor(rdi=vm, rsi=pf, rdx=out_val)
; Connects RFC 6455 WebSocket client over ws:// (TCP) or wss:// (TLS 1.3).
vm_exec_ws_ctor:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; Stack: [0..1023]=io_buf, [1024..1279]=host, [1280..1535]=path,
    ;        [1536..1551]=rand16, [1552..1583]=b64_key, [1584..1599]=sockaddr,
    ;        [1600]=uptr, [1608]=ulen, [1616]=host_len, [1624]=path_len,
    ;        [1632]=port, [1636]=is_tls, [1640]=slot_idx, [1644]=ip_be32
    sub rsp, 1664
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    ; Claim a free or closed WS slot
    lea r14, [rel g_ws_slots]
    xor ecx, ecx
.find_slot:
    cmp ecx, WS_MAX_SLOTS
    jae .reuse_closed
    cmp qword [r14 + WS_VM_PTR], 0
    je .got_slot
    add r14, WS_SLOT_SIZE
    inc ecx
    jmp .find_slot
.reuse_closed:
    lea r14, [rel g_ws_slots]
    xor ecx, ecx
.rc_l:
    cmp ecx, WS_MAX_SLOTS
    jae .done
    cmp dword [r14 + WS_STATE], 3
    je .got_slot
    add r14, WS_SLOT_SIZE
    inc ecx
    jmp .rc_l

.got_slot:
    mov [rsp + 1640], ecx
    mov rdi, r14
    mov esi, WS_SLOT_SIZE
    call mem_zero
    mov [r14 + WS_VM_PTR], rbx
    mov dword [r14 + WS_FD], -1
    mov dword [r14 + WS_STATE], 3
    mov dword [r14 + WS_ONOPEN_FN], -1
    mov dword [r14 + WS_ONMSG_FN], -1
    mov dword [r14 + WS_ONCLOSE_FN], -1

    ; Always return JVT_WS handle (readyState=3 if connect fails)
    mov dword [r13 + VAL_TYPE], JVT_WS
    mov eax, [rsp + 1640]
    mov [r13 + VAL_DATA], rax

    cmp qword [r12 + PF_ARGC], 1
    jb .done
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 1600]
    lea rcx, [rsp + 1608]
    call val_to_str

    ; Parse ws:// or wss:// URL
    mov rsi, [rsp + 1600]
    mov rcx, [rsp + 1608]
    mov dword [rsp + 1636], 0
    mov dword [rsp + 1632], 80
    cmp rcx, 6
    jb .done
    cmp dword [rsi], "wss:"
    jne .chk_ws
    cmp word [rsi + 4], "//"
    jne .done
    mov dword [rsp + 1636], 1
    mov dword [rsp + 1632], 443
    add rsi, 6
    sub rcx, 6
    jmp .parse_host
.chk_ws:
    cmp dword [rsi], "ws:/"
    jne .done
    cmp byte [rsi + 4], '/'
    jne .done
    add rsi, 5
    sub rcx, 5

.parse_host:
    ; Extract host up to ':', '/', or end
    xor edx, edx
.ph_l:
    cmp rdx, rcx
    jae .ph_end
    mov al, [rsi + rdx]
    cmp al, ':'
    je .ph_end
    cmp al, '/'
    je .ph_end
    cmp edx, 254
    jae .ph_end
    mov [rsp + 1024 + rdx], al
    inc edx
    jmp .ph_l
.ph_end:
    mov byte [rsp + 1024 + rdx], 0
    mov [rsp + 1616], rdx
    test rdx, rdx
    jz .done
    add rsi, rdx
    sub rcx, rdx

    ; Optional :port
    test rcx, rcx
    jz .def_path
    cmp byte [rsi], ':'
    jne .parse_path
    inc rsi
    dec rcx
    xor eax, eax
.pp_l:
    test rcx, rcx
    jz .pp_d
    movzx edx, byte [rsi]
    sub edx, '0'
    cmp edx, 9
    ja .pp_d
    imul eax, 10
    add eax, edx
    inc rsi
    dec rcx
    jmp .pp_l
.pp_d:
    test eax, eax
    jz .parse_path
    mov [rsp + 1632], eax

.parse_path:
    test rcx, rcx
    jz .def_path
    cmp rcx, 254
    jbe .pl_ok
    mov rcx, 254
.pl_ok:
    mov [rsp + 1624], rcx
    lea rdi, [rsp + 1280]
    mov rdx, rcx
    call mem_copy
    mov rcx, [rsp + 1624]
    mov byte [rsp + 1280 + rcx], 0
    jmp .do_dns
.def_path:
    mov word [rsp + 1280], '/'
    mov qword [rsp + 1624], 1

.do_dns:
    lea rdi, [rsp + 1024]
    mov rsi, [rsp + 1616]
    lea rdx, [rsp + 1644]
    call dns_resolve
    test rax, rax
    js .done

    ; TCP socket + connect
    mov edi, AF_INET
    mov esi, SOCK_STREAM
    xor edx, edx
    call sys_socket
    test rax, rax
    js .done
    mov [r14 + WS_FD], eax
    mov r15d, eax

    ; Fill sockaddr_in
    mov qword [rsp + 1584], 0
    mov qword [rsp + 1592], 0
    mov word [rsp + 1584], AF_INET
    mov eax, [rsp + 1632]
    xchg al, ah                 ; htons(port)
    mov [rsp + 1586], ax
    mov eax, [rsp + 1644]
    mov [rsp + 1588], eax

    mov edi, r15d
    lea rsi, [rsp + 1584]
    mov edx, 16
    call sys_connect
    test rax, rax
    js .fail_conn

    ; Optional TLS 1.3 handshake for wss://
    cmp dword [rsp + 1636], 0
    je .build_req
    lea rdi, [r14 + WS_TLS_OFF]
    mov esi, r15d
    lea rdx, [rsp + 1024]
    mov rcx, [rsp + 1616]
    call tls_connect
    test rax, rax
    js .fail_conn
    mov dword [r14 + WS_IS_TLS], 1

.build_req:
    ; Generate 16 random bytes -> Base64 Sec-WebSocket-Key
    lea rdi, [rsp + 1536]
    mov esi, 16
    xor edx, edx
    call sys_getrandom
    lea rdi, [rsp + 1536]
    mov esi, 16
    lea rdx, [rsp + 1552]
    mov ecx, 32
    call base64_encode
    mov r15, rax                ; key_len

    ; Build HTTP/1.1 Upgrade request into [rsp..1023]
    mov rdi, rsp
    lea rsi, [rel s_ws_hdr1]
    mov edx, 4
    call mem_copy
    lea rdi, [rsp + 4]
    lea rsi, [rsp + 1280]
    mov rdx, [rsp + 1624]
    push rdi
    call mem_copy
    pop rdi
    add rdi, [rsp + 1624]
    lea rsi, [rel s_ws_hdr2]
    mov edx, 17
    push rdi
    call mem_copy
    pop rdi
    add rdi, 17
    lea rsi, [rsp + 1024]
    mov rdx, [rsp + 1616]
    push rdi
    call mem_copy
    pop rdi
    add rdi, [rsp + 1616]
    lea rsi, [rel s_ws_hdr3]
    mov edx, 64
    push rdi
    call mem_copy
    pop rdi
    add rdi, 64
    lea rsi, [rsp + 1552]
    mov rdx, r15
    push rdi
    call mem_copy
    pop rdi
    add rdi, r15
    lea rsi, [rel s_ws_hdr4]
    mov edx, 31
    push rdi
    call mem_copy
    pop rdi
    add rdi, 31
    sub rdi, rsp                ; total req len

    mov rdx, rdi
    mov rdi, r14
    mov rsi, rsp
    call vm_ws_raw_write
    test rax, rax
    js .fail_conn

    ; Read HTTP/1.1 101 Switching Protocols response until \r\n\r\n
    xor r15d, r15d
.read_resp:
    cmp r15d, 1020
    jae .fail_conn
    mov rdi, r14
    lea rsi, [rsp + r15]
    mov edx, 1
    call vm_ws_raw_read
    cmp rax, 1
    jne .fail_conn
    inc r15d
    cmp r15d, 4
    jb .read_resp
    cmp dword [rsp + r15 - 4], 0x0A0D0A0D
    jne .read_resp
    mov byte [rsp + r15], 0

    ; Verify " 101 " in response status line
    mov rdi, rsp
    mov rsi, r15
    lea rdx, [rel s_ws_101]
    mov ecx, 5
    call str_find_substr
    test rax, rax
    js .fail_conn

    mov dword [r14 + WS_STATE], 1 ; OPEN!
    jmp .done

.fail_conn:
    mov rdi, r14
    call vm_ws_close_slot
.done:
    add rsp, 1664
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; vm_exec_ws(rdi=vm, rsi=pf, rdx=out_val)
vm_exec_ws:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14d, [r12 + PF_OBJ + VAL_DATA] ; slot_idx
    mov edi, r14d
    call vm_ws_slot_ptr
    test rax, rax
    jz .done
    mov r15, rax

    ; ws.send(str)
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_send]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .chk_close
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, r15
    mov esi, 0x01               ; text frame
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    call vm_ws_send_frame
    ; Poll briefly (5ms) so fast echo servers dispatch onmessage right away
    mov rdi, rbx
    mov esi, r14d
    mov edx, 5
    call vm_ws_poll_slot
    jmp .done

.chk_close:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_close]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .chk_poll
    mov rdi, r15
    call vm_ws_close_slot
    jmp .done

.chk_poll:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_poll]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .done
    mov edx, 10
    cmp qword [r12 + PF_ARGC], 1
    jb .do_poll
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    mov edx, eax
.do_poll:
    mov rdi, rbx
    mov esi, r14d
    call vm_ws_poll_slot
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax

.done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; WebGL 3D Context Bindings (calls src/render/webgl.asm)
; ============================================================================
vm_webgl_get_prop:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rel s_COLOR_BUF_BIT]
    mov ecx, 16
    call str_eq
    test eax, eax
    jz .p2
    mov eax, 0x4000
    jmp .set_i
.p2:
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rel s_DEPTH_BUF_BIT]
    mov ecx, 16
    call str_eq
    test eax, eax
    jz .p3
    mov eax, 0x0100
    jmp .set_i
.p3:
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rel s_DEPTH_TEST]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .p4
    mov eax, 0x0B71
    jmp .set_i
.p4:
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rel s_TRIANGLES]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .done
    mov eax, 4
.set_i:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
.done:
    pop r13
    pop r12
    pop rbx
    ret

; Helper: f64 in [rdi] (JsVal*) -> clamped 0..255 byte in eax
vm_val_to_u8_norm:
    call val_to_f64
    mulsd xmm0, [rel f64_255]
    cvttsd2si eax, xmm0
    test eax, eax
    jns .c255
    xor eax, eax
.c255:
    cmp eax, 255
    jbe .ok
    mov eax, 255
.ok:
    ret

; vm_exec_webgl(rdi=vm, rsi=pf, rdx=out_val)
vm_exec_webgl:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 128                ; [0..63]=f32[16] MVP/light, [64..87]=rx/ry/rz f64
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14d, [r12 + PF_OBJ + VAL_DATA] ; canvas_idx
    cmp r14d, MAX_CANVASES
    jae .done

    ; gl.clearColor(r, g, b, a)
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_clearColor]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .chk_clear
    cmp qword [r12 + PF_ARGC], 3
    jb .done
    lea rdi, [r12 + PF_ARGS]
    call vm_val_to_u8_norm
    shl eax, 16                 ; R
    mov r15d, eax
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call vm_val_to_u8_norm
    shl eax, 8                  ; G
    or r15d, eax
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 2]
    call vm_val_to_u8_norm      ; B
    or r15d, eax
    mov eax, 255
    cmp qword [r12 + PF_ARGC], 4
    jb .cc_a
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 3]
    call vm_val_to_u8_norm
.cc_a:
    shl eax, 24                 ; A
    or r15d, eax
    lea rcx, [rel g_webgl_clear_col]
    mov [rcx + r14 * 4], r15d
    jmp .done

.chk_clear:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_clear]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .chk_mvp
    lea rcx, [rel g_webgl_clear_col]
    mov esi, [rcx + r14 * 4]
    mov edi, r14d
    call webgl_clear
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    jmp .done

.chk_mvp:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_setMVP]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .chk_light
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    jne .done
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .done
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r15, [r11 +  rax]
    pop r11
    mov ecx, [r15 + HARR_LEN]
    cmp ecx, 16
    jb .done
    xor ecx, ecx
.mvp_l:
    cmp ecx, 16
    jae .mvp_go
    push rcx
    imul rax, rcx, VAL_SIZE
    mov rdi, [r15 + HARR_DATA]
    add rdi, rax
    call val_to_f64
    cvtsd2ss xmm0, xmm0
    pop rcx
    movss [rsp + rcx * 4], xmm0
    inc ecx
    jmp .mvp_l
.mvp_go:
    mov edi, r14d
    mov rsi, rsp
    call webgl_set_mvp
    jmp .done

.chk_light:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_setLight]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .chk_wire
    cmp qword [r12 + PF_ARGC], 3
    jb .done
    xor ecx, ecx
.lt_l:
    cmp ecx, 3
    jae .lt_go
    push rcx
    imul rax, rcx, VAL_SIZE
    lea rdi, [r12 + PF_ARGS + rax]
    call val_to_f64
    cvtsd2ss xmm0, xmm0
    pop rcx
    movss [rsp + rcx * 4], xmm0
    inc ecx
    jmp .lt_l
.lt_go:
    mov edi, r14d
    mov rsi, rsp
    call webgl_set_light
    jmp .done

.chk_wire:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_setWireframe]
    mov ecx, 12
    call str_eq
    test eax, eax
    jz .chk_torus
    xor esi, esi
    cmp qword [r12 + PF_ARGC], 1
    jb .wf_go
    lea rdi, [r12 + PF_ARGS]
    call val_is_truthy
    mov esi, eax
.wf_go:
    mov edi, r14d
    call webgl_set_wireframe
    jmp .done

.chk_torus:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_drawTorus]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .chk_ico
    xor r15d, r15d              ; mesh_id = 0 (torus)
    jmp .do_preset

.chk_ico:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_drawIcosahedron]
    mov ecx, 15
    call str_eq
    test eax, eax
    jz .chk_cube
    mov r15d, 1                 ; mesh_id = 1 (icosahedron)
    jmp .do_preset

.chk_cube:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_drawCube]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .chk_preset
    mov r15d, 2                 ; mesh_id = 2 (dual/cube)
    jmp .do_preset

.chk_preset:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_drawPreset]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .chk_tris
    xor r15d, r15d
    xorpd xmm0, xmm0
    movsd [rsp + 64], xmm0
    movsd [rsp + 72], xmm0
    movsd [rsp + 80], xmm0
    mov dword [rsp + 88], 0
    cmp qword [r12 + PF_ARGC], 1
    jb .pr_go
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    mov r15d, eax               ; mesh_id
    cmp qword [r12 + PF_ARGC], 2
    jb .pr_go
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_f64
    movsd [rsp + 64], xmm0
    cmp qword [r12 + PF_ARGC], 3
    jb .pr_go
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 2]
    call val_to_f64
    movsd [rsp + 72], xmm0
    cmp qword [r12 + PF_ARGC], 4
    jb .pr_go
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 3]
    call val_to_f64
    movsd [rsp + 80], xmm0
    cmp qword [r12 + PF_ARGC], 5
    jb .pr_go
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 4]
    call val_is_truthy
    mov [rsp + 88], eax
    jmp .pr_go

.do_preset:
    xorpd xmm0, xmm0
    movsd [rsp + 64], xmm0
    movsd [rsp + 72], xmm0
    movsd [rsp + 80], xmm0
    mov dword [rsp + 88], 0
    cmp qword [r12 + PF_ARGC], 1
    jb .pr_go
    lea rdi, [r12 + PF_ARGS]
    call val_to_f64
    movsd [rsp + 64], xmm0
    cmp qword [r12 + PF_ARGC], 2
    jb .pr_go
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_f64
    movsd [rsp + 72], xmm0
    cmp qword [r12 + PF_ARGC], 3
    jb .pr_go
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 2]
    call val_to_f64
    movsd [rsp + 80], xmm0
    cmp qword [r12 + PF_ARGC], 4
    jb .pr_go
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 3]
    call val_is_truthy
    mov [rsp + 88], eax
.pr_go:
    mov edi, r14d               ; canvas_idx
    mov esi, r15d               ; mesh_id
    movsd xmm0, [rsp + 64]
    movsd xmm1, [rsp + 72]
    movsd xmm2, [rsp + 80]
    mov edx, [rsp + 88]         ; wireframe
    call webgl_draw_preset
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    jmp .done

.chk_tris:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_drawTriangles]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .done                    ; viewport / enable safely no-op
    cmp qword [r12 + PF_ARGC], 4
    jb .done
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    jne .done
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_ARR
    jne .done
    cmp dword [r12 + PF_ARGS + VAL_SIZE * 2 + VAL_TYPE], JVT_ARR
    jne .done
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 3]
    call val_to_int
    cmp rax, 1
    jl .done
    cmp rax, 1024
    jle .tc_ok
    mov eax, 1024
.tc_ok:
    mov r15d, eax               ; tri_count
    ; Allocate temp buffer: verts(9*4) + norms(9*4) + cols(4) = 76 bytes/tri
    imul rdi, r15, 76
    add rdi, 64
    mov [rsp + 96], rdi
    call mem_alloc_pages
    test rax, rax
    jz .done
    mov [rsp + 104], rax        ; buf_base (verts)
    imul rcx, r15, 36
    lea rdx, [rax + rcx]
    mov [rsp + 112], rdx        ; norms
    lea rdx, [rdx + rcx]
    mov [rsp + 120], rdx        ; cols

    ; Convert vertsArr -> f32[tri_count * 9]
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .free_tris
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r8, [r11 +  rax]
    pop r11
    imul r9d, r15d, 9
    mov r10, [rsp + 104]
    xor ecx, ecx
.cv_v:
    cmp ecx, r9d
    jae .cv_n_init
    cmp ecx, [r8 + HARR_LEN]
    jae .cv_n_init
    push rcx
    push r8
    push r9
    push r10
    imul rax, rcx, VAL_SIZE
    mov rdi, [r8 + HARR_DATA]
    add rdi, rax
    call val_to_f64
    cvtsd2ss xmm0, xmm0
    pop r10
    pop r9
    pop r8
    pop rcx
    movss [r10 + rcx * 4], xmm0
    inc ecx
    jmp .cv_v

.cv_n_init:
    mov eax, [r12 + PF_ARGS + VAL_SIZE + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .free_tris
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r8, [r11 +  rax]
    pop r11
    mov r10, [rsp + 112]
    xor ecx, ecx
.cv_n:
    cmp ecx, r9d
    jae .cv_c_init
    cmp ecx, [r8 + HARR_LEN]
    jae .cv_c_init
    push rcx
    push r8
    push r9
    push r10
    imul rax, rcx, VAL_SIZE
    mov rdi, [r8 + HARR_DATA]
    add rdi, rax
    call val_to_f64
    cvtsd2ss xmm0, xmm0
    pop r10
    pop r9
    pop r8
    pop rcx
    movss [r10 + rcx * 4], xmm0
    inc ecx
    jmp .cv_n

.cv_c_init:
    mov eax, [r12 + PF_ARGS + VAL_SIZE * 2 + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .free_tris
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r8, [r11 +  rax]
    pop r11
    mov r10, [rsp + 120]
    xor ecx, ecx
.cv_c:
    cmp ecx, r15d
    jae .draw_tris_go
    cmp ecx, [r8 + HARR_LEN]
    jae .draw_tris_go
    push rcx
    push r8
    push r10
    imul rax, rcx, VAL_SIZE
    mov rdi, [r8 + HARR_DATA]
    add rdi, rax
    call val_to_int
    pop r10
    pop r8
    pop rcx
    mov [r10 + rcx * 4], eax
    inc ecx
    jmp .cv_c

.draw_tris_go:
    mov edi, r14d
    mov rsi, [rsp + 104]
    mov rdx, [rsp + 112]
    mov rcx, [rsp + 120]
    mov r8d, r15d
    call webgl_draw_triangles
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], r15

.free_tris:
    mov rdi, [rsp + 104]
    mov rsi, [rsp + 96]
    call mem_free_pages

.done:
    add rsp, 128
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Web Audio API Bindings (AudioContext / OfflineAudioContext -> audio.asm)
; ============================================================================
vm_audioctx_get_prop:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi                ; sampleRate
    mov r12, rsi                ; name_ptr
    mov r13, rdx                ; name_len
    mov r14, rcx                ; out_val

    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel s_destination]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .chk_sr
    mov dword [r14 + VAL_TYPE], JVT_OBJ
    mov qword [r14 + VAL_DATA], OBJ_AUDIO_DEST
    jmp .done
.chk_sr:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel s_sampleRate]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .chk_ct
    mov dword [r14 + VAL_TYPE], JVT_INT
    mov [r14 + VAL_DATA], rbx
    jmp .done
.chk_ct:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel s_currentTime]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .done
    mov dword [r14 + VAL_TYPE], JVT_FLOAT
    mov qword [r14 + VAL_DATA], 0
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_exec_audioctx(rdi=vm, rsi=pf, rdx=out_val)
vm_exec_audioctx:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 2096               ; [0..2047]=f32[512] waveform, [2048..2071]=tmp_val
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    ; ctx.createOscillator()
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_createOsc]
    mov ecx, 16
    call str_eq
    test eax, eax
    jz .chk_gain

    ; Create frequency AudioParam { value: 440.0 }
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax               ; freq_obj_id
    mov dword [rsp + 2048 + VAL_TYPE], JVT_FLOAT
    mov rax, [rel f64_440]
    mov [rsp + 2048 + VAL_DATA], rax
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_value]
    mov ecx, 5
    lea r8, [rsp + 2048]
    call vm_hobj_set

    ; Create osc HOBJ { type: "sine", frequency: freq_obj }
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r15d, eax               ; osc_obj_id
    imul rcx, r15, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_AUDIONODE
    mov qword [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], 1     ; kind = osc
    mov qword [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], -1   ; connected gain = none

    mov dword [rsp + 2048 + VAL_TYPE], JVT_STR
    lea rax, [rel s_sine]
    mov [rsp + 2048 + VAL_DATA], rax
    mov qword [rsp + 2048 + VAL_LEN], 4
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_type]
    mov ecx, 4
    lea r8, [rsp + 2048]
    call vm_hobj_set

    mov dword [rsp + 2048 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 2048 + VAL_DATA], r14
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_frequency]
    mov ecx, 9
    lea r8, [rsp + 2048]
    call vm_hobj_set

    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r15
    jmp .done

.chk_gain:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_createGain]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .chk_wf

    ; Create gain AudioParam { value: 1.0 }
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    mov dword [rsp + 2048 + VAL_TYPE], JVT_FLOAT
    mov rax, [rel f64_one]
    mov [rsp + 2048 + VAL_DATA], rax
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_value]
    mov ecx, 5
    lea r8, [rsp + 2048]
    call vm_hobj_set

    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r15d, eax
    imul rcx, r15, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_AUDIONODE
    mov qword [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], 2     ; kind = gain
    mov qword [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], -1

    mov dword [rsp + 2048 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 2048 + VAL_DATA], r14
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_gain]
    mov ecx, 4
    lea r8, [rsp + 2048]
    call vm_hobj_set

    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r15
    jmp .done

.chk_wf:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_getWaveform]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .chk_reset

    mov r14d, 128               ; default n
    cmp qword [r12 + PF_ARGC], 1
    jb .wf_t
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    cmp rax, 1
    jl .wf_t
    cmp rax, 512
    jle .wf_n_ok
    mov eax, 512
.wf_n_ok:
    mov r14d, eax
.wf_t:
    xorpd xmm0, xmm0
    cmp qword [r12 + PF_ARGC], 2
    jb .wf_call
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_f64
.wf_call:
    mov rdi, rsp
    mov esi, r14d
    call audio_get_waveform

    mov rdi, rbx
    mov esi, r14d
    call vm_harr_new
    test eax, eax
    js .done
    mov r15d, eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax

    xor ecx, ecx
.wf_push:
    cmp ecx, r14d
    jae .done
    push rcx
    cvtss2sd xmm0, [rsp + 8 + rcx * 4]
    mov dword [rsp + 8 + 2048 + VAL_TYPE], JVT_FLOAT
    movsd [rsp + 8 + 2048 + VAL_DATA], xmm0
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rsp + 8 + 2048]
    call vm_harr_push
    pop rcx
    inc ecx
    jmp .wf_push

.chk_reset:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_reset]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .done
    call audio_reset

.done:
    add rsp, 2096
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; vm_exec_audionode(rdi=vm, rsi=pf, rdx=out_val, rcx=hobj_ptr)
vm_exec_audionode:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [0..23]=tmp1, [24..47]=tmp2, [48]=freq, [56]=gain, [64]=start, [72]=dur, [80]=p1, [88]=l1
    sub rsp, 96
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx

    ; node.connect(dest)
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_connect]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .chk_start
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    ; If osc connecting to gain HOBJ, save gain HOBJ id in HOBJ_EXTRA2
    cmp qword [r14 + HOBJ_EXTRA], 1
    jne .conn_ret
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .conn_ret
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .conn_ret
    imul rcx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_AUDIONODE
    jz .conn_ret
    cmp qword [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], 2
    jne .conn_ret
    mov [r14 + HOBJ_EXTRA2], rax
.conn_ret:
    mov rdi, r13
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    jmp .done

.chk_start:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_start]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .done                    ; stop() cleanly no-ops
    cmp qword [r14 + HOBJ_EXTRA], 1
    jne .done

    ; Defaults: wave=0(sine), freq=440.0, gain=0.5, start=0.0, dur=10.0
    xor r15d, r15d
    mov rax, [rel f64_440]
    mov [rsp + 48], rax
    mov rax, [rel f64_half]
    mov [rsp + 56], rax
    mov qword [rsp + 64], 0
    mov rax, [rel f64_ten]
    mov [rsp + 72], rax

    ; Read osc.type
    lea rdi, [rsp + 0]
    call val_set_null
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_type]
    mov ecx, 4
    lea r8, [rsp + 0]
    call vm_hobj_get
    cmp dword [rsp + 0 + VAL_TYPE], JVT_STR
    jne .get_freq
    mov rdi, [rsp + 0 + VAL_DATA]
    mov rsi, [rsp + 0 + VAL_LEN]
    lea rdx, [rel s_square]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jz .chk_saw
    mov r15d, 1
    jmp .get_freq
.chk_saw:
    mov rdi, [rsp + 0 + VAL_DATA]
    mov rsi, [rsp + 0 + VAL_LEN]
    lea rdx, [rel s_sawtooth]
    mov ecx, 8
    call str_eq_ci
    test eax, eax
    jz .chk_tri
    mov r15d, 2
    jmp .get_freq
.chk_tri:
    mov rdi, [rsp + 0 + VAL_DATA]
    mov rsi, [rsp + 0 + VAL_LEN]
    lea rdx, [rel s_triangle]
    mov ecx, 8
    call str_eq_ci
    test eax, eax
    jz .get_freq
    mov r15d, 3

.get_freq:
    lea rdi, [rsp + 0]
    call val_set_null
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_frequency]
    mov ecx, 9
    lea r8, [rsp + 0]
    call vm_hobj_get
    cmp dword [rsp + 0 + VAL_TYPE], JVT_HOBJ
    jne .get_gain
    lea rdi, [rsp + 24]
    call val_set_null
    mov rdi, rbx
    mov esi, [rsp + 0 + VAL_DATA]
    lea rdx, [rel s_value]
    mov ecx, 5
    lea r8, [rsp + 24]
    call vm_hobj_get
    lea rdi, [rsp + 24]
    call val_to_f64
    movsd [rsp + 48], xmm0

.get_gain:
    mov rax, [r14 + HOBJ_EXTRA2]
    test rax, rax
    js .get_args
    lea rdi, [rsp + 0]
    call val_set_null
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_gain]
    mov ecx, 4
    lea r8, [rsp + 0]
    call vm_hobj_get
    cmp dword [rsp + 0 + VAL_TYPE], JVT_HOBJ
    jne .get_args
    lea rdi, [rsp + 24]
    call val_set_null
    mov rdi, rbx
    mov esi, [rsp + 0 + VAL_DATA]
    lea rdx, [rel s_value]
    mov ecx, 5
    lea r8, [rsp + 24]
    call vm_hobj_get
    lea rdi, [rsp + 24]
    call val_to_f64
    movsd [rsp + 56], xmm0

.get_args:
    cmp qword [r12 + PF_ARGC], 1
    jb .call_audio
    lea rdi, [r12 + PF_ARGS]
    call val_to_f64
    movsd [rsp + 64], xmm0
    cmp qword [r12 + PF_ARGC], 2
    jb .call_audio
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_f64
    movsd [rsp + 72], xmm0

.call_audio:
    mov edi, r15d
    movsd xmm0, [rsp + 48]
    movsd xmm1, [rsp + 56]
    movsd xmm2, [rsp + 64]
    movsd xmm3, [rsp + 72]
    call audio_add_osc

.done:
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret


; ============================================================================
; Phase 5 SPA / ES6+ / Web API Runtime
; Prototypes, class/extends/super/this, Promise + Microtasks + async/await,
; Map/Set, ArrayBuffer + TypedArrays, RegExp (-> regex.asm), URL/URLSearchParams,
; FormData, MutationObserver, ShadowDOM, Object/Array SPA helpers.
; ============================================================================

; vm_lookup_p5_builtin(rdi=name_ptr, rsi=name_len) -> eax = OBJ_* or 0
vm_lookup_p5_builtin:
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi

%macro CHK_P5B 3
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel %1]
    mov ecx, %2
    call str_eq
    test eax, eax
    jz %%next
    mov eax, %3
    jmp .ret
%%next:
%endmacro

    CHK_P5B s_Promise,          7,  OBJ_PROMISE_CTOR
    CHK_P5B s_Map,              3,  OBJ_MAP_CTOR
    CHK_P5B s_Set,              3,  OBJ_SET_CTOR
    CHK_P5B s_ArrayBuffer,      11, OBJ_ARRAYBUF_CTOR
    CHK_P5B s_Int32Array,       10, OBJ_INT32ARRAY_CTOR
    CHK_P5B s_Float32Array,     12, OBJ_FLOAT32ARRAY_CT
    CHK_P5B s_Float64Array,     12, OBJ_FLOAT64ARRAY_CT
    CHK_P5B s_RegExp,           6,  OBJ_REGEXP_CTOR
    CHK_P5B s_URL,              3,  OBJ_URL_CTOR
    CHK_P5B s_URLSearchParams,  15, OBJ_URLSP_CTOR
    CHK_P5B s_FormData,         8,  OBJ_FORMDATA_CTOR
    CHK_P5B s_MutationObserver, 16, OBJ_MUTOBS_CTOR
    CHK_P5B s_Object,           6,  OBJ_OBJECT_NS
    CHK_P5B s_Array,            5,  OBJ_ARRAY_NS

    xor eax, eax
.ret:
    pop r13
    pop r12
    ret

; vm_val_eq(rdi=val1, rsi=val2) -> eax (1 loose-equal, 0 not equal)
vm_val_eq:
    mov eax, [rdi + VAL_TYPE]
    cmp eax, [rsi + VAL_TYPE]
    jne .chk_num_eq
    cmp eax, JVT_STR
    je .str_eq
    cmp eax, JVT_NULL
    je .eq1
    cmp eax, JVT_FLOAT
    je .flt_eq
    mov rcx, [rdi + VAL_DATA]
    cmp rcx, [rsi + VAL_DATA]
    sete al
    movzx eax, al
    ret
.chk_num_eq:
    ; int == float or int == bool loose comparison
    cmp eax, JVT_INT
    je .cne_r
    cmp eax, JVT_FLOAT
    jne .ne
.cne_r:
    mov ecx, [rsi + VAL_TYPE]
    cmp ecx, JVT_INT
    je .flt_eq
    cmp ecx, JVT_FLOAT
    jne .ne
.flt_eq:
    push rsi
    call val_to_f64
    sub rsp, 16
    movsd [rsp], xmm0
    mov rdi, [rsp + 16]
    call val_to_f64
    ucomisd xmm0, [rsp]
    lea rsp, [rsp + 24]
    jp .ne
    sete al
    movzx eax, al
    ret
.str_eq:
    mov rax, [rdi + VAL_LEN]
    cmp rax, [rsi + VAL_LEN]
    jne .ne
    mov rdx, [rsi + VAL_DATA]
    mov rcx, [rsi + VAL_LEN]
    mov rdi, [rdi + VAL_DATA]
    mov rsi, rax
    call str_eq
    ret
.eq1:
    mov eax, 1
    ret
.ne:
    xor eax, eax
    ret

; vm_val_strict_eq(rdi=val1, rsi=val2) -> eax (1 ===, 0 !==)
; Distinguishes null (VAL_DATA=1) from undefined (VAL_DATA=0), and NaN !== NaN!
vm_val_strict_eq:
    mov eax, [rdi + VAL_TYPE]
    mov ecx, [rsi + VAL_TYPE]
    cmp eax, ecx
    jne .chk_if
    cmp eax, JVT_STR
    je .str_eq
    cmp eax, JVT_FLOAT
    je .flt_eq
    mov rcx, [rdi + VAL_DATA]
    cmp rcx, [rsi + VAL_DATA]
    sete al
    movzx eax, al
    ret
.chk_if:
    cmp eax, JVT_INT
    je .if2
    cmp eax, JVT_FLOAT
    jne .ne
.if2:
    cmp ecx, JVT_INT
    je .flt_eq
    cmp ecx, JVT_FLOAT
    jne .ne
.flt_eq:
    push rsi
    call val_to_f64
    sub rsp, 16
    movsd [rsp], xmm0
    mov rdi, [rsp + 16]
    call val_to_f64
    ucomisd xmm0, [rsp]
    lea rsp, [rsp + 24]
    jp .ne
    sete al
    movzx eax, al
    ret
.str_eq:
    mov rax, [rdi + VAL_LEN]
    cmp rax, [rsi + VAL_LEN]
    jne .ne
    mov rdx, [rsi + VAL_DATA]
    mov rcx, [rsi + VAL_LEN]
    mov rdi, [rdi + VAL_DATA]
    mov rsi, rax
    call str_eq
    ret
.ne:
    xor eax, eax
    ret

; ============================================================================
; Microtask Queue & Promise Engine
; ============================================================================

; vm_enqueue_mt(rdi=vm, esi=fn_idx, edx=next_promise_id, rcx=arg_val_ptr, r8d=is_catch)
vm_enqueue_mt:
    push rbx
    push r12
    mov rbx, rdi
    mov eax, [rbx + VM_MT_TAIL]
    mov r9d, eax
    sub r9d, [rbx + VM_MT_HEAD]
    cmp r9d, VM_MT_CAP
    jae .full
    inc dword [rbx + VM_MT_TAIL]
    and eax, VM_MT_CAP - 1
    shl rax, 6
    lea r12, [rbx + VM_MT_OFF + rax]
    mov [r12 + MT_FN_IDX], esi
    mov [r12 + MT_PROMISE_ID], edx
    mov [r12 + MT_IS_CATCH], r8d
    lea rdi, [r12 + MT_ARG]
    test rcx, rcx
    jz .null_arg
    mov rsi, rcx
    call val_copy
    jmp .full
.null_arg:
    call val_set_null
.full:
    pop r12
    pop rbx
    ret

; vm_drain_microtasks(rdi=vm) -> eax = number of microtasks drained
; Drains queued Promise/MutationObserver/async-resume microtasks in FIFO order.
vm_drain_microtasks:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=arg_copy, [rsp+24..47]=ret_val, [rsp+48]=saved_err, [rsp+56]=budget, [rsp+60]=ran,
    ; [rsp+64..87]=saved_last_val, [rsp+88..99]=saved_async_ctx/susp/step
    sub rsp, 128
    mov rbx, rdi
    xor eax, eax
    mov ecx, [rbx + VM_MT_HEAD]
    cmp ecx, [rbx + VM_MT_TAIL]
    je .done_nosave
    lea rdi, [rsp + 64]
    lea rsi, [rbx + VM_LAST_VAL]
    call val_copy
    mov eax, [rbx + VM_ASYNC_CTX]
    mov [rsp + 88], eax
    mov eax, [rbx + VM_ASYNC_SUSP]
    mov [rsp + 92], eax
    mov eax, [rbx + VM_ASYNC_STEP]
    mov [rsp + 96], eax
    mov dword [rbx + VM_ASYNC_CTX], -1
    mov dword [rbx + VM_ASYNC_SUSP], 0
    mov dword [rbx + VM_ASYNC_STEP], 0
    mov dword [rsp + 56], 1024  ; max microtasks per drain
    mov dword [rsp + 60], 0     ; drained count

.loop:
    cmp dword [rsp + 56], 0
    je .done
    cmp dword [rel g_js_timed_out], 0
    jne .done
    ; Respect overall JS wall-clock deadline during microtask drains too
    mov rax, [rel g_js_drain_deadline]
    test rax, rax
    jz .mt_dl_ok
    call sys_now_us
    xor edx, edx
    mov ecx, 1000
    div rcx
    cmp rax, [rel g_js_drain_deadline]
    jb .mt_dl_ok
    mov dword [rel g_js_timed_out], 1
    jmp .done
.mt_dl_ok:
    dec dword [rsp + 56]
    mov eax, [rbx + VM_MT_HEAD]
    cmp eax, [rbx + VM_MT_TAIL]
    je .done
    inc dword [rbx + VM_MT_HEAD]
    inc dword [rsp + 60]
    and eax, VM_MT_CAP - 1
    shl rax, 6
    lea r12, [rbx + VM_MT_OFF + rax]
    mov r13d, [r12 + MT_FN_IDX]
    mov r14d, [r12 + MT_PROMISE_ID]
    mov r15d, [r12 + MT_IS_CATCH]
    mov rdi, rsp
    lea rsi, [r12 + MT_ARG]
    call val_copy

    ; Save & clear error around microtask invocation
    mov eax, [rbx + VM_ERROR]
    mov [rsp + 48], eax
    mov dword [rbx + VM_ERROR], 0

    ; Mode 4: async function resume (r13d = ctx HOBJ id)
    cmp r15d, 4
    jne .mt_chk_obs
    mov rdi, rbx
    mov esi, r13d
    call vm_async_resume
    jmp .restore_err

.mt_chk_obs:
    ; Mode 0x80: 2-arg Observer callback cb(entries, observer)
    cmp r15d, 0x80
    jne .mt_chk_imgload
    sub rsp, 64
    ; [rsp..23] = arg0 (entries), [rsp+24..47] = arg1 (observer HOBJ r14d)
    mov rdi, rsp
    lea rsi, [rsp + 64]
    call val_copy
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 24 + VAL_DATA], r14
    mov qword [rsp + 24 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r13d
    mov rdx, rsp
    mov ecx, 2
    lea r8, [rsp + 64 + 24]
    call js_call_fn
    add rsp, 64
    jmp .restore_err

.mt_chk_imgload:
    ; Mode 0x81: Async DOM "load" + .onload dispatch (e.g. HTMLImageElement.src)
    cmp r15d, 0x81
    jne .mt_not_async
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_ev_load]
    mov ecx, 4
    xor r8d, r8d
    lea r9, [rel s_onload_k]
    call js_fire_ev_and_prop
    jmp .restore_err

.mt_not_async:
    ; Decode mode = r15d & 0x0F (0=then, 1=catch, 2=finally-ok, 3=finally-rej),
    ; flags: 0x10=JVT_NATIVE_FN, 0x20=OBJ_PROM_RESOLVE, 0x40=OBJ_PROM_REJECT
    test r15d, 0x60
    jnz .mt_call_prom_fn
    mov eax, r15d
    and eax, 0x0F
    cmp eax, 2
    jae .mt_finally

    ; Normal .then / .catch callback: cb(arg)
    test r15d, 0x10
    jnz .mt_call_nat1
    mov rdi, rbx
    mov esi, r13d
    mov rdx, rsp
    mov ecx, 1
    lea r8, [rsp + 24]
    call js_call_fn
    jmp .mt_after_cb
.mt_call_nat1:
    mov rdi, rbx
    mov esi, r13d
    xor edx, edx
    mov rcx, rsp
    mov r8d, 1
    lea r9, [rsp + 24]
    call es_call_native_fn
    jmp .mt_after_cb
.mt_call_prom_fn:
    xor ecx, ecx
    test r15d, 0x40
    setnz cl                    ; 0=resolve, 1=reject
    mov rdi, rbx
    mov esi, r13d               ; target promise id
    mov rdx, rsp                ; arg JsVal
    call vm_promise_settle
    lea rdi, [rsp + 24]
    call val_set_null
    mov eax, r15d
    and eax, 0x0F
    cmp eax, 2
    jae .mt_after_fin
    jmp .mt_after_cb

.mt_finally:
    ; .finally(cb): call cb() with 0 args, then forward original settled value/reason!
    test r15d, 0x10
    jnz .mt_call_nat0
    mov rdi, rbx
    mov esi, r13d
    mov rdx, rsp
    xor ecx, ecx
    lea r8, [rsp + 24]
    call js_call_fn
    jmp .mt_after_fin
.mt_call_nat0:
    mov rdi, rbx
    mov esi, r13d
    xor edx, edx
    mov rcx, rsp
    xor r8d, r8d
    lea r9, [rsp + 24]
    call es_call_native_fn
.mt_after_fin:
    test r14d, r14d
    js .restore_err
    cmp dword [rbx + VM_ERROR], 2
    je .mt_threw
    ; If finally callback returned a rejected Promise, propagate its rejection!
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    jne .mt_fin_fwd
    mov eax, [rsp + 24 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .mt_fin_fwd
    imul rcx, rax, HOBJ_SIZE
    mov edx, [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS]
    test edx, OBJF_PROMISE
    jz .mt_fin_fwd
    test edx, OBJF_REJECTED
    jnz .mt_inner_rej
.mt_fin_fwd:
    mov rdi, rbx
    mov esi, r14d
    mov rdx, rsp                ; original settled value (mode=2) or rejection reason (mode=3)
    mov ecx, r15d
    and ecx, 0x0F
    sub ecx, 2                  ; 0 if finally-ok, 1 if finally-rej
    call vm_promise_settle
    jmp .restore_err

.mt_after_cb:
    ; Settle downstream promise if MT_PROMISE_ID >= 0
    test r14d, r14d
    js .restore_err
    cmp dword [rbx + VM_ERROR], 2
    je .mt_threw
    ; vm_promise_settle automatically flattens/chains fulfilled, rejected, and pending Promises!
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rsp + 24]
    xor ecx, ecx
    call vm_promise_settle
    jmp .restore_err

.mt_inner_rej:
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_dunder_err]
    mov ecx, 5
    lea r8, [rsp + 24]
    call vm_hobj_get
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rsp + 24]
    mov ecx, 1
    call vm_promise_settle
    jmp .restore_err

.mt_threw:
    mov dword [rbx + VM_ERROR], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rbx + VM_THROW_VAL]
    mov ecx, 1
    call vm_promise_settle

.restore_err:
    mov eax, [rsp + 48]
    test eax, eax
    jz .loop
    mov [rbx + VM_ERROR], eax
    jmp .loop

.done:
    mov eax, [rsp + 88]
    mov [rbx + VM_ASYNC_CTX], eax
    mov eax, [rsp + 92]
    mov [rbx + VM_ASYNC_SUSP], eax
    mov eax, [rsp + 96]
    mov [rbx + VM_ASYNC_STEP], eax
    lea rdi, [rbx + VM_LAST_VAL]
    lea rsi, [rsp + 64]
    call val_copy
    mov eax, [rsp + 60]
.done_nosave:
    add rsp, 128
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; vm_promise_make_rejected(rdi=vm, rsi=err_val, rdx=out_val)
vm_promise_make_rejected:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .fail
    mov ecx, eax
    imul rdx, rcx, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rdx + HOBJ_FLAGS], OBJF_PROMISE | OBJF_REJECTED
    push rcx
    mov rdi, rbx
    mov esi, ecx
    lea rdx, [rel s_dunder_err]
    mov ecx, 5
    mov r8, r12
    call vm_hobj_set
    pop rcx
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rcx
    mov qword [r13 + VAL_LEN], 0
    jmp .ret
.fail:
    mov rdi, r13
    call val_set_null
.ret:
    pop r13
    pop r12
    pop rbx
    ret

; Internal: vm_promise_attach_rx(rdi=vm, esi=p_id, edx=next_p_id, ecx=is_fin, r8=on_ok_ptr, r9=on_err_ptr)
; Appends a reaction HOBJ to pending promise p_id["_rx"] array.
vm_promise_attach_rx:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                 ; [rsp..23]=tmp_val, [rsp+24]=on_ok_ptr, [rsp+32]=on_err_ptr, [rsp+40]=is_fin
    mov rbx, rdi
    mov r12d, esi               ; p_id
    mov r13d, edx               ; next_p_id
    mov [rsp + 40], ecx         ; is_fin
    mov [rsp + 24], r8          ; on_ok_ptr or 0
    mov [rsp + 32], r9          ; on_err_ptr or 0

    ; Get or create p_id["_rx"] array
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_dunder_rx]
    mov ecx, 3
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .new_rx_arr
    cmp dword [rsp + VAL_TYPE], JVT_ARR
    jne .new_rx_arr
    mov r14d, [rsp + VAL_DATA]
    jmp .mk_rx
.new_rx_arr:
    mov rdi, rbx
    mov esi, 4
    call vm_harr_new
    test eax, eax
    js .done
    mov r14d, eax
    mov dword [rsp + VAL_TYPE], JVT_ARR
    mov [rsp + VAL_DATA], r14
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_dunder_rx]
    mov ecx, 3
    mov r8, rsp
    call vm_hobj_set
.mk_rx:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r15d, eax               ; rx_id
    imul rcx, r15, HOBJ_SIZE
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r13
    mov eax, [rsp + 40]
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], rax
    mov r8, [rsp + 24]
    test r8, r8
    jz .chk_er
    cmp dword [r8 + VAL_TYPE], JVT_NULL
    je .chk_er
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_rx_ok]
    mov ecx, 2
    call vm_hobj_set
.chk_er:
    mov r8, [rsp + 32]
    test r8, r8
    jz .push_rx
    cmp dword [r8 + VAL_TYPE], JVT_NULL
    je .push_rx
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_rx_er]
    mov ecx, 2
    call vm_hobj_set
.push_rx:
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r15
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    mov rdx, rsp
    call vm_harr_push
.done:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_promise_settle(rdi=vm, esi=p_id, rdx=val_ptr, ecx=is_reject)
; Helper: _vm_cb_to_mt(rdi=val_ptr, esi=base_mode) -> eax=mt_flags (-1 if not callable), edx=mt_fn_idx
_vm_cb_to_mt:
    mov ecx, [rdi + VAL_TYPE]
    cmp ecx, JVT_FN
    je .fn
    cmp ecx, JVT_NATIVE_FN
    je .nfn
    cmp ecx, JVT_OBJ
    jne .no
    mov rax, [rdi + VAL_DATA]
    cmp rax, OBJ_PROM_RESOLVE_FN
    je .pres
    cmp rax, OBJ_PROM_REJECT_FN
    je .prej
.no:
    mov eax, -1
    ret
.fn:
    mov eax, esi
    mov edx, [rdi + VAL_DATA]
    ret
.nfn:
    mov eax, esi
    or eax, 0x10
    mov edx, [rdi + VAL_DATA]
    ret
.pres:
    mov eax, esi
    or eax, 0x20
    mov edx, [rdi + VAL_EXTRA]
    ret
.prej:
    mov eax, esi
    or eax, 0x40
    mov edx, [rdi + VAL_EXTRA]
    ret

vm_promise_settle:
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=settled_val, [rsp+24..47]=tmp1, [rsp+48..71]=tmp2, [rsp+72]=arr_id, [rsp+76]=arr_len, [rsp+80]=idx
    sub rsp, 96
    mov rbx, rdi
    mov r12d, esi
    mov r14d, ecx
    cmp r12d, VM_MAX_OBJS
    jae .done
    ; Copy *val_ptr locally so recursive settlements never clobber caller's buffer!
    mov rdi, rsp
    mov rsi, rdx
    call val_copy
    imul rax, r12, HOBJ_SIZE
    lea r15, [rbx + VM_OBJS_OFF + rax]
    test dword [r15 + HOBJ_FLAGS], OBJF_PENDING
    jz .done

    ; If fulfilling with another Promise, flatten/chain it!
    test r14d, r14d
    jnz .commit_settle
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    jne .commit_settle
    mov eax, [rsp + VAL_DATA]
    cmp eax, r12d
    je .commit_settle
    cmp eax, VM_MAX_OBJS
    jae .commit_settle
    imul rcx, rax, HOBJ_SIZE
    mov edx, [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS]
    test edx, OBJF_PROMISE
    jz .commit_settle
    test edx, OBJF_SELF_RESOLVE
    jnz .commit_settle
    test edx, OBJF_PENDING
    jz .inner_settled
    ; Inner promise is still pending: forward its future settlement to p_id!
    mov rdi, rbx
    mov esi, eax
    mov edx, r12d
    xor ecx, ecx
    xor r8d, r8d
    xor r9d, r9d
    call vm_promise_attach_rx
    jmp .done
.inner_settled:
    test edx, OBJF_REJECTED
    jnz .inner_rej
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_pv_key]
    mov ecx, 3
    mov r8, rsp
    call vm_hobj_get
    jmp .commit_settle
.inner_rej:
    mov r14d, 1
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_dunder_err]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_get

.commit_settle:
    and dword [r15 + HOBJ_FLAGS], ~OBJF_PENDING
    test r14d, r14d
    jnz .store_rej
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_pv_key]
    mov ecx, 3
    mov r8, rsp
    call vm_hobj_set
    jmp .dispatch_rx
.store_rej:
    or dword [r15 + HOBJ_FLAGS], OBJF_REJECTED
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_dunder_err]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_set

.dispatch_rx:
    ; Dispatch all attached .then/.catch/.finally reactions in p_id["_rx"]
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_dunder_rx]
    mov ecx, 3
    lea r8, [rsp + 24]
    call vm_hobj_get
    test eax, eax
    jz .dispatch_acb
    cmp dword [rsp + 24 + VAL_TYPE], JVT_ARR
    jne .dispatch_acb
    mov eax, [rsp + 24 + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .dispatch_acb
    mov [rsp + 72], eax
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov ecx, [r11 +  rax + HARR_LEN]
    pop r11
    mov [rsp + 76], ecx
    mov dword [rsp + 80], 0
.rx_loop:
    mov edx, [rsp + 80]
    cmp edx, [rsp + 76]
    jae .dispatch_acb
    mov rdi, rbx
    mov esi, [rsp + 72]
    lea rcx, [rsp + 24]
    call vm_harr_get
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    jne .rx_next
    mov r13d, [rsp + 24 + VAL_DATA] ; rx_id
    cmp r13d, VM_MAX_OBJS
    jae .rx_next
    imul rax, r13, HOBJ_SIZE
    mov r15d, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA]  ; next_p_id
    mov r8d, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA2]  ; is_fin
    test r8d, r8d
    jnz .rx_is_fin
    ; Normal .then / .catch reaction
    lea rdx, [rel s_rx_ok]
    test r14d, r14d
    jz .rx_get_cb
    lea rdx, [rel s_rx_er]
.rx_get_cb:
    mov rdi, rbx
    mov esi, r13d
    mov ecx, 2
    lea r8, [rsp + 48]
    call vm_hobj_get
    test eax, eax
    jz .rx_fwd
    xor esi, esi
    test r14d, r14d
    setnz sil                   ; 0=ok, 1=catch
    lea rdi, [rsp + 48]
    call _vm_cb_to_mt
    test eax, eax
    js .rx_fwd
    mov r8d, eax
    mov esi, edx
    jmp .rx_enq_go
.rx_is_fin:
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_rx_ok]
    mov ecx, 2
    lea r8, [rsp + 48]
    call vm_hobj_get
    test eax, eax
    jz .rx_fwd
    mov esi, 2                  ; 2=finally-ok
    test r14d, r14d
    jz .rx_ft
    mov esi, 3                  ; 3=finally-rej
.rx_ft:
    lea rdi, [rsp + 48]
    call _vm_cb_to_mt
    test eax, eax
    js .rx_fwd
    mov r8d, eax
    mov esi, edx
.rx_enq_go:
    mov rdi, rbx
    mov edx, r15d
    mov rcx, rsp
    call vm_enqueue_mt
    jmp .rx_next
.rx_fwd:
    mov rdi, rbx
    mov esi, r15d
    mov rdx, rsp
    mov ecx, r14d
    call vm_promise_settle
.rx_next:
    inc dword [rsp + 80]
    jmp .rx_loop

.dispatch_acb:
    ; Dispatch all suspended async function activations waiting on p_id["_acb"]!
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_dunder_acb]
    mov ecx, 4
    lea r8, [rsp + 24]
    call vm_hobj_get
    test eax, eax
    jz .done
    cmp dword [rsp + 24 + VAL_TYPE], JVT_ARR
    jne .done
    mov eax, [rsp + 24 + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .done
    mov [rsp + 72], eax
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov ecx, [r11 +  rax + HARR_LEN]
    pop r11
    mov [rsp + 76], ecx
    mov dword [rsp + 80], 0
.acb_loop:
    mov edx, [rsp + 80]
    cmp edx, [rsp + 76]
    jae .done
    mov rdi, rbx
    mov esi, [rsp + 72]
    lea rcx, [rsp + 24]
    call vm_harr_get
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    jne .acb_next
    mov r13d, [rsp + 24 + VAL_DATA] ; ctx_id
    cmp r13d, VM_MAX_OBJS
    jae .acb_next
    ; Push settled value onto ctx's vals_arr (low 32 bits of HOBJ_EXTRA2)
    imul rax, r13, HOBJ_SIZE
    mov esi, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA2]
    mov rdi, rbx
    mov rdx, rsp
    call vm_harr_push
    ; Push is_reject (0 or 1) onto ctx["_err"] array
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_async_err]
    mov ecx, 4
    lea r8, [rsp + 48]
    call vm_hobj_get
    test eax, eax
    jz .acb_enq
    cmp dword [rsp + 48 + VAL_TYPE], JVT_ARR
    jne .acb_enq
    mov esi, [rsp + 48 + VAL_DATA]
    mov dword [rsp + 48 + VAL_TYPE], JVT_INT
    xor eax, eax
    test r14d, r14d
    setnz al
    mov [rsp + 48 + VAL_DATA], rax
    mov qword [rsp + 48 + VAL_LEN], 0
    mov rdi, rbx
    lea rdx, [rsp + 48]
    call vm_harr_push
.acb_enq:
    ; Enqueue async-resume microtask (MT_IS_CATCH = 4, MT_FN_IDX = ctx_id)
    mov rdi, rbx
    mov esi, r13d
    mov edx, -1
    xor ecx, ecx
    mov r8d, 4
    call vm_enqueue_mt
.acb_next:
    inc dword [rsp + 80]
    jmp .acb_loop

.done:
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_promise_then_catch(rdi=vm, rsi=pf, rdx=out_val, ecx=mode)
; mode: 0 = .then(onOk, onErr), 1 = .catch(onErr), 2 = .finally(onFinally)
vm_promise_then_catch:
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=val_tmp, [rsp+24..47]=next_p_val, [rsp+48..71]=on_ok_val, [rsp+72..95]=on_err_val
    sub rsp, 96
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14d, ecx               ; mode (0=then, 1=catch, 2=finally)

    ; Allocate downstream pending Promise next_p
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r15d, eax               ; next_p id
    imul rcx, r15, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_PROMISE | OBJF_PENDING
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 24 + VAL_DATA], r15
    mov qword [rsp + 24 + VAL_LEN], 0
    mov rdi, r13
    lea rsi, [rsp + 24]
    call val_copy

    ; Initialize on_ok_val and on_err_val to null/undefined
    lea rdi, [rsp + 48]
    call val_set_null
    lea rdi, [rsp + 72]
    call val_set_null

    cmp r14d, 1
    je .is_catch_args
    cmp r14d, 2
    je .is_fin_args
    ; mode == 0 (.then(onOk, onErr))
    cmp qword [r12 + PF_ARGC], 1
    jb .chk_state
    lea rdi, [r12 + PF_ARGS]
    xor esi, esi
    call _vm_cb_to_mt
    test eax, eax
    js .chk_arg2
    lea rdi, [rsp + 48]
    lea rsi, [r12 + PF_ARGS]
    call val_copy
.chk_arg2:
    cmp qword [r12 + PF_ARGC], 2
    jb .chk_state
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    xor esi, esi
    call _vm_cb_to_mt
    test eax, eax
    js .chk_state
    lea rdi, [rsp + 72]
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    call val_copy
    jmp .chk_state

.is_catch_args:
    cmp qword [r12 + PF_ARGC], 1
    jb .chk_state
    lea rdi, [r12 + PF_ARGS]
    xor esi, esi
    call _vm_cb_to_mt
    test eax, eax
    js .chk_state
    lea rdi, [rsp + 72]
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    jmp .chk_state

.is_fin_args:
    cmp qword [r12 + PF_ARGC], 1
    jb .chk_state
    lea rdi, [r12 + PF_ARGS]
    xor esi, esi
    call _vm_cb_to_mt
    test eax, eax
    js .chk_state
    lea rdi, [rsp + 48]
    lea rsi, [r12 + PF_ARGS]
    call val_copy

.chk_state:
    mov eax, [r12 + PF_OBJ + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    mov edx, [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS]
    test edx, OBJF_PENDING
    jnz .attach_pending
    test edx, OBJF_REJECTED
    jnz .already_rej

    ; Already fulfilled: extract resolved value into [rsp..23]
    test edx, OBJF_SELF_RESOLVE
    jz .unw_ok
    mov rdi, rsp
    lea rsi, [r12 + PF_OBJ]
    call val_copy
    jmp .disp_ok
.unw_ok:
    mov rdi, rsp
    call val_set_null
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_pv_key]
    mov ecx, 3
    mov r8, rsp
    call vm_hobj_get
.disp_ok:
    xor esi, esi
    cmp r14d, 2
    jne .dok_chk
    mov esi, 2                  ; finally-ok
.dok_chk:
    lea rdi, [rsp + 48]
    call _vm_cb_to_mt
    test eax, eax
    js .fwd_ok
    mov r8d, eax
    mov esi, edx
    mov rdi, rbx
    mov edx, r15d
    mov rcx, rsp
    call vm_enqueue_mt
    jmp .done
.fwd_ok:
    mov rdi, rbx
    mov esi, r15d
    mov rdx, rsp
    xor ecx, ecx
    call vm_promise_settle
    jmp .done

.already_rej:
    mov rdi, rsp
    call val_set_null
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_dunder_err]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_get
    ; For finally (mode==2), callback is in [rsp+48] with mt_mode=3; else in [rsp+72] with mt_mode=1
    cmp r14d, 2
    je .arej_fin
    lea rdi, [rsp + 72]
    mov esi, 1
    call _vm_cb_to_mt
    test eax, eax
    js .fwd_err
    mov r8d, eax
    mov esi, edx
    mov rdi, rbx
    mov edx, r15d
    mov rcx, rsp
    call vm_enqueue_mt
    jmp .done
.arej_fin:
    lea rdi, [rsp + 48]
    mov esi, 3                  ; finally-rej
    call _vm_cb_to_mt
    test eax, eax
    js .fwd_err
    mov r8d, eax
    mov esi, edx
    mov rdi, rbx
    mov edx, r15d
    mov rcx, rsp
    call vm_enqueue_mt
    jmp .done
.fwd_err:
    mov rdi, rbx
    mov esi, r15d
    mov rdx, rsp
    mov ecx, 1
    call vm_promise_settle
    jmp .done

.attach_pending:
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    mov edx, r15d
    xor ecx, ecx
    cmp r14d, 2
    sete cl
    lea r8, [rsp + 48]
    lea r9, [rsp + 72]
    call vm_promise_attach_rx

.done:
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_async_resume(rdi=vm, esi=ctx_id)
; Resumes a suspended async function activation from its saved ctx HOBJ.
vm_async_resume:
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=saved_this, [rsp+24..47]=tmp_out, [rsp+48..71]=ctx_this
    sub rsp, 80
    mov rbx, rdi
    mov r12d, esi
    cmp r12d, VM_MAX_OBJS
    jae .done
    ; Save current VM_THIS_VAL
    mov rdi, rsp
    lea rsi, [rbx + VM_THIS_VAL]
    call val_copy
    ; Load saved this_val from ctx["_t"]
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_async_t]
    mov ecx, 2
    lea r8, [rsp + 48]
    call vm_hobj_get
    test eax, eax
    jz .got_this
    lea rdi, [rbx + VM_THIS_VAL]
    lea rsi, [rsp + 48]
    call val_copy
.got_this:
    imul rax, r12, HOBJ_SIZE
    mov r13d, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA]       ; fn_idx (low 32 bits)
    mov r14, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA2]
    shr r14, 32                                             ; args_arr_id (high 32 bits)
    xor edx, edx
    xor ecx, ecx
    cmp r14d, [rbx + VM_ARRS_CAP]
    jae .do_resume
    shl r14, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov rdx, [r11 +  r14 + HARR_DATA]
    pop r11
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov ecx, [r11 +  r14 + HARR_LEN]
    pop r11
.do_resume:
    mov [rbx + VM_ASYNC_RESUME], r12d
    mov rdi, rbx
    mov esi, r13d
    lea r8, [rsp + 24]
    call js_call_fn
    mov dword [rbx + VM_ASYNC_RESUME], -1
    ; Restore VM_THIS_VAL
    lea rdi, [rbx + VM_THIS_VAL]
    mov rsi, rsp
    call val_copy
.done:
    add rsp, 80
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_gen_step(rdi=vm, esi=ctx_id, edx=mode [0=next,1=throw,2=return], rcx=arg_val_or_0, r8=out_val)
; Executes one ES6 Generator step and returns { value, done } in out_val.
vm_gen_step:
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=saved_this, [rsp+24..47]=arg_val, [rsp+48..71]=ret_val, [rsp+72..95]=sub_val,
    ; [rsp+96..119]=tmp_val, [rsp+120..143]=res_val, [rsp+144]=mode, [rsp+148]=done_flag, [rsp+152]=vals_arr
    sub rsp, 168
    mov rbx, rdi
    mov r12d, esi               ; ctx_id
    mov [rsp + 144], edx        ; mode
    mov r15, r8                 ; out_val
    mov dword [rsp + 148], 1    ; default done = true

    lea rdi, [rsp + 24]
    call val_set_null
    test rcx, rcx
    jz .gs_arg_ok
    lea rdi, [rsp + 24]
    mov rsi, rcx
    call val_copy
.gs_arg_ok:
    lea rdi, [rsp + 48]
    call val_set_null
    cmp r12d, VM_MAX_OBJS
    jae .gs_make_res

    ; Read state (high 32 of HOBJ_EXTRA) and vals_arr (low 32 of HOBJ_EXTRA2)
    imul rax, r12, HOBJ_SIZE
    mov rdx, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA]
    shr rdx, 32                 ; state: 0=init, 1=done, 2=suspended
    mov ecx, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA2]
    mov [rsp + 152], ecx        ; vals_arr_id

    cmp edx, 1
    jne .gs_not_done
    ; Already completed generator!
    cmp dword [rsp + 144], 1    ; throw()
    je .gs_throw_arg
    cmp dword [rsp + 144], 2    ; return(v)
    jne .gs_make_res
    lea rdi, [rsp + 48]
    lea rsi, [rsp + 24]
    call val_copy
    jmp .gs_make_res
.gs_throw_arg:
    lea rdi, [rbx + VM_THROW_VAL]
    lea rsi, [rsp + 24]
    call val_copy
    mov dword [rbx + VM_ERROR], 2
    jmp .gs_exit

.gs_not_done:
    ; return(v) closes generator immediately
    cmp dword [rsp + 144], 2
    jne .gs_chk_sub
    imul rax, r12, HOBJ_SIZE
    mov ecx, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA]
    mov r9, 1
    shl r9, 32
    or r9, rcx
    mov [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA], r9
    lea rdi, [rsp + 72]
    call val_set_null
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_gen_sub]
    mov ecx, 4
    lea r8, [rsp + 72]
    call vm_hobj_set
    lea rdi, [rsp + 48]
    lea rsi, [rsp + 24]
    call val_copy
    jmp .gs_make_res

.gs_chk_sub:
    ; Check active delegated `yield*` sub-iterator in ctx["_sub"]
    lea rdi, [rsp + 72]
    call val_set_null
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_gen_sub]
    mov ecx, 4
    lea r8, [rsp + 72]
    call vm_hobj_get
    test eax, eax
    jz .gs_no_sub
    cmp dword [rsp + 72 + VAL_TYPE], JVT_HOBJ
    jne .gs_no_sub
    ; Delegate next(arg) or throw(arg) to sub-iterator!
    lea rdx, [rel s_next_vm]
    mov ecx, 4
    cmp dword [rsp + 144], 1
    jne .gs_sub_lookup
    lea rdx, [rel s_throw_vm]
    mov ecx, 5
.gs_sub_lookup:
    mov rdi, rbx
    mov esi, [rsp + 72 + VAL_DATA]
    lea r8, [rsp + 96]
    call vm_hobj_get
    test eax, eax
    jz .gs_sub_clear_outer
    mov rdi, rbx
    lea rsi, [rsp + 96]
    lea rdx, [rsp + 72]         ; this = sub
    lea rcx, [rsp + 24]         ; arg
    mov r8d, 1
    lea r9, [rsp + 120]         ; res = {value, done}
    call js_call_val
    cmp dword [rbx + VM_ERROR], 2
    je .gs_sub_threw
    cmp dword [rbx + VM_ERROR], 0
    jne .gs_exit
    cmp dword [rsp + 120 + VAL_TYPE], JVT_HOBJ
    jne .gs_sub_clear_outer
    lea rdi, [rsp + 48]
    call val_set_null
    mov rdi, rbx
    mov esi, [rsp + 120 + VAL_DATA]
    lea rdx, [rel s_value_vm]
    mov ecx, 5
    lea r8, [rsp + 48]
    call vm_hobj_get
    lea rdi, [rsp + 96]
    call val_set_null
    mov rdi, rbx
    mov esi, [rsp + 120 + VAL_DATA]
    lea rdx, [rel s_done_vm]
    mov ecx, 4
    lea r8, [rsp + 96]
    call vm_hobj_get
    lea rdi, [rsp + 96]
    call val_is_truthy
    test eax, eax
    jnz .gs_sub_finished
    ; Sub-iterator yielded again -> return {value: res.value, done: false} without replaying outer!
    mov dword [rsp + 148], 0
    jmp .gs_make_res
.gs_sub_threw:
    ; Sub-iterator threw -> clear _sub, push throw_val + err=1, replay outer so try/catch sees it!
    mov dword [rbx + VM_ERROR], 0
    lea rdi, [rsp + 24]
    lea rsi, [rbx + VM_THROW_VAL]
    call val_copy
    mov dword [rsp + 144], 1
    jmp .gs_sub_clear_outer
.gs_sub_finished:
    ; Sub-iterator finished -> clear _sub, push res.value + err=0, replay outer!
    lea rdi, [rsp + 24]
    lea rsi, [rsp + 48]
    call val_copy
    mov dword [rsp + 144], 0
.gs_sub_clear_outer:
    lea rdi, [rsp + 96]
    call val_set_null
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_gen_sub]
    mov ecx, 4
    lea r8, [rsp + 96]
    call vm_hobj_set
    jmp .gs_push_val

.gs_no_sub:
    imul rax, r12, HOBJ_SIZE
    mov rdx, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA]
    shr rdx, 32
    test edx, edx
    jnz .gs_push_val
    ; First call (state==0): if mode==1 (throw before start), mark done and throw!
    cmp dword [rsp + 144], 1
    jne .gs_run_body
    mov ecx, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA]
    mov r9, 1
    shl r9, 32
    or r9, rcx
    mov [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA], r9
    jmp .gs_throw_arg

.gs_push_val:
    ; Push sent/resolved value to vals_arr and mode==1 flag to err_arr
    mov rdi, rbx
    mov esi, [rsp + 152]
    lea rdx, [rsp + 24]
    call vm_harr_push
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_async_err]
    mov ecx, 4
    lea r8, [rsp + 96]
    call vm_hobj_get
    test eax, eax
    jz .gs_run_body
    cmp dword [rsp + 96 + VAL_TYPE], JVT_ARR
    jne .gs_run_body
    mov esi, [rsp + 96 + VAL_DATA]
    mov dword [rsp + 96 + VAL_TYPE], JVT_INT
    xor eax, eax
    cmp dword [rsp + 144], 1
    sete al
    mov [rsp + 96 + VAL_DATA], rax
    mov qword [rsp + 96 + VAL_LEN], 0
    mov rdi, rbx
    lea rdx, [rsp + 96]
    call vm_harr_push

.gs_run_body:
    ; Save VM_THIS_VAL and load ctx["_t"]
    mov rdi, rsp
    lea rsi, [rbx + VM_THIS_VAL]
    call val_copy
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_async_t]
    mov ecx, 2
    lea r8, [rsp + 96]
    call vm_hobj_get
    test eax, eax
    jz .gs_call_fn
    lea rdi, [rbx + VM_THIS_VAL]
    lea rsi, [rsp + 96]
    call val_copy
.gs_call_fn:
    imul rax, r12, HOBJ_SIZE
    mov r13d, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA] ; fn_idx
    mov r14, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA2]
    shr r14, 32                 ; args_arr_id
    xor edx, edx
    xor ecx, ecx
    cmp r14d, [rbx + VM_ARRS_CAP]
    jae .gs_invoke
    shl r14, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov rdx, [r11 + r14 + HARR_DATA]
    mov ecx, [r11 + r14 + HARR_LEN]
    pop r11
.gs_invoke:
    mov [rbx + VM_ASYNC_RESUME], r12d
    mov rdi, rbx
    mov esi, r13d
    lea r8, [rsp + 48]
    call js_call_fn
    mov dword [rbx + VM_ASYNC_RESUME], -1
    ; Restore VM_THIS_VAL
    lea rdi, [rbx + VM_THIS_VAL]
    mov rsi, rsp
    call val_copy
    cmp dword [rbx + VM_ERROR], 0
    jne .gs_exit
    ; Check new state (2 = suspended/not done, 1 = completed/done)
    imul rax, r12, HOBJ_SIZE
    mov rdx, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA]
    shr rdx, 32
    xor eax, eax
    cmp edx, 2
    setne al
    mov [rsp + 148], eax

.gs_make_res:
    ; Build { value: [rsp+48], done: bool([rsp+148]) } in r15
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .gs_exit
    mov r13d, eax
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_value_vm]
    mov ecx, 5
    lea r8, [rsp + 48]
    call vm_hobj_set
    mov dword [rsp + 96 + VAL_TYPE], JVT_BOOL
    mov eax, [rsp + 148]
    mov [rsp + 96 + VAL_DATA], rax
    mov qword [rsp + 96 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_done_vm]
    mov ecx, 4
    lea r8, [rsp + 96]
    call vm_hobj_set
    mov dword [r15 + VAL_TYPE], JVT_HOBJ
    mov [r15 + VAL_DATA], r13
    mov qword [r15 + VAL_LEN], 0
.gs_exit:
    add rsp, 168
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_exec_promise_ns(rdi=vm, rsi=pf, rdx=out_val)
; Handles Promise.resolve(v) and Promise.reject(e)
vm_exec_promise_ns:
    push rbx
    push r12
    push r13
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, rsp
    call val_set_null
    cmp qword [r12 + PF_ARGC], 1
    jb .chk_m
    mov rdi, rsp
    lea rsi, [r12 + PF_ARGS]
    call val_copy
.chk_m:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_resolve]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .chk_rej
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_wrap
    jmp .done
.chk_rej:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_reject]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .done
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_make_rejected
.done:
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

; vm_await_val(rdi=vm, rsi=val_inout)
; Supports real pending-Promise suspension/resumption inside async functions,
; memoized step replay on resume, and rejected Promise throws.
vm_await_val:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                 ; [rsp..23]=tmp_val, [rsp+24]=step, [rsp+28]=vals_arr_id, [rsp+32]=err_arr_id
    mov rbx, rdi
    mov r12, rsi
    mov r13d, [rbx + VM_ASYNC_CTX]
    mov dword [rsp + 28], -1
    mov dword [rsp + 32], -1

    ; If inside an async function activation, check memoized step cache first!
    test r13d, r13d
    js .no_ctx
    mov eax, [rbx + VM_ASYNC_STEP]
    mov [rsp + 24], eax
    inc dword [rbx + VM_ASYNC_STEP]
    imul rcx, r13, HOBJ_SIZE
    mov r14d, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2] ; vals_arr_id (low 32 bits)
    mov [rsp + 28], r14d
    ; Fetch err_arr_id from ctx["_err"]
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_async_err]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .chk_cache
    cmp dword [rsp + VAL_TYPE], JVT_ARR
    jne .chk_cache
    mov eax, [rsp + VAL_DATA]
    mov [rsp + 32], eax
.chk_cache:
    cmp r14d, [rbx + VM_ARRS_CAP]
    jae .no_ctx
    mov rcx, r14
    shl rcx, 5
    mov eax, [rsp + 24]         ; step
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    cmp eax, [r11 +  rcx + HARR_LEN]
    pop r11
    jae .no_ctx
    ; Replay cached settled value for this await step!
    mov rdi, rbx
    mov esi, r14d
    mov edx, eax
    mov rcx, r12
    call vm_harr_get
    ; Check parallel _err flag: if 1, throw this value!
    mov esi, [rsp + 32]
    test esi, esi
    js .done
    mov rdi, rbx
    mov edx, [rsp + 24]
    mov rcx, rsp
    call vm_harr_get
    cmp qword [rsp + VAL_DATA], 0
    je .done
    lea rdi, [rbx + VM_THROW_VAL]
    mov rsi, r12
    call val_copy
    mov dword [rbx + VM_ERROR], 2
    jmp .done

.no_ctx:
    ; Check if val_inout is an OBJF_PROMISE HOBJ
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .memo_ok
    mov r15d, [r12 + VAL_DATA]
    cmp r15d, VM_MAX_OBJS
    jae .memo_ok
    imul rcx, r15, HOBJ_SIZE
    mov edx, [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS]
    test edx, OBJF_PROMISE
    jz .memo_ok

    ; If pending, drain microtasks first (resolves chained .then() promises immediately)
    test edx, OBJF_PENDING
    jz .prom_settled
    mov rdi, rbx
    call vm_drain_microtasks
    imul rcx, r15, HOBJ_SIZE
    mov edx, [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS]
    test edx, OBJF_PENDING
    jz .prom_settled

    ; STILL PENDING! If inside async fn, attach ctx_id to p["_acb"] and suspend!
    test r13d, r13d
    js .pend_nocontext
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_dunder_acb]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .new_acb
    cmp dword [rsp + VAL_TYPE], JVT_ARR
    jne .new_acb
    mov r14d, [rsp + VAL_DATA]
    jmp .push_acb
.new_acb:
    mov rdi, rbx
    mov esi, 4
    call vm_harr_new
    test eax, eax
    js .pend_nocontext
    mov r14d, eax
    mov dword [rsp + VAL_TYPE], JVT_ARR
    mov [rsp + VAL_DATA], r14
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_dunder_acb]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
.push_acb:
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r13
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    mov rdx, rsp
    call vm_harr_push
    mov dword [rbx + VM_ASYNC_SUSP], 1
.pend_nocontext:
    mov rdi, r12
    call val_set_null
    jmp .done

.prom_settled:
    test edx, OBJF_REJECTED
    jnz .rej
    test edx, OBJF_SELF_RESOLVE
    jnz .memo_ok
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_pv_key]
    mov ecx, 3
    mov r8, r12
    call vm_hobj_get
.memo_ok:
    ; If inside async fn, memoize settled value & 0 err flag for future resumes!
    test r13d, r13d
    js .done
    mov esi, [rsp + 28]
    test esi, esi
    js .done
    mov rdi, rbx
    mov rdx, r12
    call vm_harr_push
    mov esi, [rsp + 32]
    test esi, esi
    js .done
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov qword [rsp + VAL_DATA], 0
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov rdx, rsp
    call vm_harr_push
    jmp .done

.rej:
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_dunder_err]
    mov ecx, 5
    lea r8, [rbx + VM_THROW_VAL]
    call vm_hobj_get
    ; Memoize rejected value & 1 err flag so catch+later-suspend replays cleanly!
    test r13d, r13d
    js .rej_throw
    mov esi, [rsp + 28]
    test esi, esi
    js .rej_throw
    mov rdi, rbx
    lea rdx, [rbx + VM_THROW_VAL]
    call vm_harr_push
    mov esi, [rsp + 32]
    test esi, esi
    js .rej_throw
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov qword [rsp + VAL_DATA], 1
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov rdx, rsp
    call vm_harr_push
.rej_throw:
    mov dword [rbx + VM_ERROR], 2
.done:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Phase 5 Built-in Constructor Dispatcher: vm_exec_p5_ctor(rdi=vm, rsi=pf, rdx=out_val)
; ============================================================================
vm_exec_p5_ctor:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rax, [r12 + PF_OBJ + VAL_DATA]

    cmp rax, OBJ_PROM_RESOLVE_FN
    je .c_prom_res
    cmp rax, OBJ_PROM_REJECT_FN
    je .c_prom_rej
    cmp rax, OBJ_PROMISE_CTOR
    je .c_promise
    cmp rax, OBJ_MAP_CTOR
    je .c_map
    cmp rax, OBJ_SET_CTOR
    je .c_set
    cmp rax, OBJ_ARRAYBUF_CTOR
    je .c_arraybuf
    cmp rax, OBJ_INT32ARRAY_CTOR
    je .c_i32arr
    cmp rax, OBJ_FLOAT32ARRAY_CT
    je .c_f32arr
    cmp rax, OBJ_FLOAT64ARRAY_CT
    je .c_f64arr
    cmp rax, OBJ_REGEXP_CTOR
    je .c_regexp
    cmp rax, OBJ_URL_CTOR
    je .c_url
    cmp rax, OBJ_URLSP_CTOR
    je .c_urlsp
    cmp rax, OBJ_FORMDATA_CTOR
    je .c_formdata
    cmp rax, OBJ_MUTOBS_CTOR
    je .c_mutobs
    jmp .done

.c_prom_res:
    xor ecx, ecx
    jmp .c_prom_settle
.c_prom_rej:
    mov ecx, 1
.c_prom_settle:
    push rcx
    mov rdi, rsp
    add rdi, 8
    call val_set_null
    cmp qword [r12 + PF_ARGC], 1
    jb .cps_go
    mov rdi, rsp
    add rdi, 8
    lea rsi, [r12 + PF_ARGS]
    call val_copy
.cps_go:
    pop rcx
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_EXTRA]
    mov rdx, rsp
    call vm_promise_settle
    jmp .done

.c_promise:
    ; new Promise((resolve, reject) => ...)
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_PROMISE | OBJF_PENDING
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    mov qword [r13 + VAL_LEN], 0
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_FN
    jne .done
    ; Build [resolve_fn, reject_fn] args on stack [rsp..47]
    mov dword [rsp + VAL_TYPE], JVT_OBJ
    mov [rsp + VAL_EXTRA], r14d
    mov qword [rsp + VAL_DATA], OBJ_PROM_RESOLVE_FN
    mov qword [rsp + VAL_LEN], 0
    mov dword [rsp + VAL_SIZE + VAL_TYPE], JVT_OBJ
    mov [rsp + VAL_SIZE + VAL_EXTRA], r14d
    mov qword [rsp + VAL_SIZE + VAL_DATA], OBJ_PROM_REJECT_FN
    mov qword [rsp + VAL_SIZE + VAL_LEN], 0
    sub rsp, 32
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    lea rdx, [rsp + 32]
    mov ecx, 2
    mov r8, rsp
    call js_call_fn
    add rsp, 32
    cmp dword [rbx + VM_ERROR], 2
    jne .done
    mov dword [rbx + VM_ERROR], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rbx + VM_THROW_VAL]
    mov ecx, 1
    call vm_promise_settle
    jmp .done

.c_map:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    mov r15d, eax
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_MAP
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r15
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], rax
    ; Set __proto__ = Map.prototype
    sub rsp, 32
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rel g_proto_map]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    add rsp, 32
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    ; Optional initial iterable array of [k, v] pairs
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    jne .done
    mov r8d, [r12 + PF_ARGS + VAL_DATA]
    shl r8, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r9d, [r11 +  r8 + HARR_LEN]
    pop r11
    xor ecx, ecx
    sub rsp, 80
.cmap_l:
    cmp ecx, r9d
    jae .cmap_d
    push rcx
    push r9
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    mov edx, ecx
    lea rcx, [rsp + 16]
    call vm_harr_get
    cmp dword [rsp + 16 + VAL_TYPE], JVT_ARR
    jne .cmap_n
    mov eax, [rsp + 16 + VAL_DATA]
    push rax
    mov rdi, rbx
    mov esi, eax
    xor edx, edx
    lea rcx, [rsp + 24 + 24]
    call vm_harr_get
    pop rax
    mov rdi, rbx
    mov esi, eax
    mov edx, 1
    lea rcx, [rsp + 16 + 48]
    call vm_harr_get
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rsp + 16 + 24]
    call vm_harr_push
    imul rcx, r14, HOBJ_SIZE
    mov esi, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2]
    mov rdi, rbx
    lea rdx, [rsp + 16 + 48]
    call vm_harr_push
.cmap_n:
    pop r9
    pop rcx
    inc ecx
    jmp .cmap_l
.cmap_d:
    add rsp, 80
    jmp .done

.c_set:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    mov r15d, eax
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_SET
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rax
    ; Set __proto__ = Set.prototype
    sub rsp, 32
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rel g_proto_set]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    add rsp, 32
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    ; Optional initial iterable array (normalizing -0.0 -> 0)
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    jne .done
    mov r8d, [r12 + PF_ARGS + VAL_DATA]
    shl r8, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r9d, [r11 +  r8 + HARR_LEN]
    pop r11
    xor ecx, ecx
    sub rsp, 32
.cset_l:
    cmp ecx, r9d
    jae .cset_d
    push rcx
    push r9
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    mov edx, ecx
    lea rcx, [rsp + 16]
    call vm_harr_get
    ; Normalize -0.0 to int 0
    cmp dword [rsp + 16 + VAL_TYPE], JVT_FLOAT
    jne .cset_dedup
    mov rax, [rsp + 16 + VAL_DATA]
    mov rdx, 0x7FFFFFFFFFFFFFFF
    test rax, rdx
    jnz .cset_dedup
    mov dword [rsp + 16 + VAL_TYPE], JVT_INT
    mov qword [rsp + 16 + VAL_DATA], 0
.cset_dedup:
    mov rax, r15
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r8, [r11 +  rax]
    pop r11
    xor edx, edx
.cset_dl:
    cmp edx, [r8 + HARR_LEN]
    jae .cset_push
    imul rax, rdx, VAL_SIZE
    mov rdi, [r8 + HARR_DATA]
    add rdi, rax
    lea rsi, [rsp + 16]
    push rdx
    push r8
    call vm_val_strict_eq
    pop r8
    pop rdx
    test eax, eax
    jnz .cset_n
    inc edx
    jmp .cset_dl
.cset_push:
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rsp + 16]
    call vm_harr_push
.cset_n:
    pop r9
    pop rcx
    inc ecx
    jmp .cset_l
.cset_d:
    add rsp, 32
    jmp .done

.c_arraybuf:
    xor r14, r14
    cmp qword [r12 + PF_ARGC], 1
    jb .ab_alloc
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    test rax, rax
    js .ab_alloc
    cmp rax, 16777216
    ja .done
    mov r14, rax
.ab_alloc:
    mov r15, r14
    test r15, r15
    jnz .ab_szok
    mov r15d, 8
.ab_szok:
    cmp r15, 16384
    ja .ab_mm
    mov rdi, rbx
    mov rsi, r15
    call vm_arena_alloc
    test rax, rax
    jz .done
    push rax
    mov rdi, rax
    mov rsi, r15
    call mem_zero
    pop rax
    jmp .ab_obj
.ab_mm:
    mov rdi, rbx
    mov rsi, r15
    call vm_mmap_alloc
    test rax, rax
    jz .done
.ab_obj:
    mov r15, rax                ; buf ptr
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    imul rcx, rax, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_ARRAYBUF
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r15
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], r14
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    jmp .done

.c_i32arr:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, 1                  ; kind 1 = Int32Array
    call vm_exec_typed_ctor
    jmp .done

.c_f32arr:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, 3                  ; kind 3 = Float32Array
    call vm_exec_typed_ctor
    jmp .done

.c_f64arr:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov ecx, 2                  ; kind 2 = Float64Array
    call vm_exec_typed_ctor
    jmp .done

.c_regexp:
    ; new RegExp(pat, flags)
    lea r14, [rel s_empty_str]
    xor r15, r15
    xor ecx, ecx                ; flags bitmask
    cmp qword [r12 + PF_ARGC], 1
    jb .crx_mk
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov r14, [rsp]
    mov r15, [rsp + 8]
    xor ecx, ecx
    cmp qword [r12 + PF_ARGC], 2
    jb .crx_mk
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp + 16]
    lea rcx, [rsp + 24]
    call val_to_str
    mov r8, [rsp + 16]
    mov r9, [rsp + 24]
    xor ecx, ecx
    xor r10, r10
.crx_fl:
    cmp r10, r9
    jae .crx_mk
    mov al, [r8 + r10]
    cmp al, 'i'
    jne .crx_fg
    or ecx, 1
.crx_fg:
    cmp al, 'g'
    jne .crx_fm
    or ecx, 2
.crx_fm:
    cmp al, 'm'
    jne .crx_fs
    or ecx, 4
.crx_fs:
    cmp al, 's'
    jne .crx_fy
    or ecx, 8
.crx_fy:
    cmp al, 'y'
    jne .crx_fu
    or ecx, 16
.crx_fu:
    cmp al, 'u'
    jne .crx_fn
    or ecx, 32
.crx_fn:
    inc r10
    jmp .crx_fl
.crx_mk:
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    mov r8, r13
    call vm_regexp_new
    jmp .done

.c_url:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call vm_exec_url_ctor
    jmp .done

.c_urlsp:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call vm_exec_urlsp_ctor
    jmp .done

.c_formdata:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    mov r15d, eax
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_FORMDATA
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r15
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], rax
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .done

.c_mutobs:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    mov r15d, -1
    cmp qword [r12 + PF_ARGC], 1
    jb .cmo_st
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_FN
    jne .cmo_st
    mov r15d, [r12 + PF_ARGS + VAL_DATA]
.cmo_st:
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_MUTOBS
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r15
    mov qword [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], -1
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14

.done:
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; ES6 Classes, extends, new, this, super
; ============================================================================

; js_parse_class_stmt(rdi=vm)
; Parses: class Name [extends Base] { ... }
js_parse_class_stmt:
    xor esi, esi
; js_parse_class_impl(rdi=vm, rsi=out_val_or_0)
; Handles both class declarations (rsi=0) and class expressions (rsi!=0):
; optional name, extends <postfix>, static/async/get/set/computed methods, static blocks, class fields!
js_parse_class_impl:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=tmp_val, [rsp+24]=name_ptr, [rsp+32]=name_len, [rsp+40]=cls_id, [rsp+48]=proto_id,
    ; [rsp+56]=mname_ptr, [rsp+64]=mname_len, [rsp+72]=is_async, [rsp+76]=is_static,
    ; [rsp+80]=accessor_kind(0=none,1=get,2=set), [rsp+88]=out_val_or_0
    sub rsp, 104
    mov rbx, rdi
    mov [rsp + 88], rsi
    mov qword [rsp + 24], 0
    mov qword [rsp + 32], 0

    mov rdi, rbx
    call js_lex_next            ; consume 'class'
    cmp dword [rbx + VM_TOK_KIND], TOK_IDENT
    jne .no_cls_name
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 24], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 32], rax
    mov rdi, rbx
    call js_lex_next
    jmp .alloc_cls
.no_cls_name:
    cmp qword [rsp + 88], 0
    je .bad                     ; class declaration requires a name

.alloc_cls:
    ; Allocate cls HOBJ & proto HOBJ (unless skipping)
    mov dword [rsp + 40], -1
    mov dword [rsp + 48], -1
    cmp dword [rbx + VM_SKIPPING], 0
    jne .chk_ext
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov [rsp + 40], eax
    imul rcx, rax, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_CLASS
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov [rsp + 48], eax
    ; cls.prototype = proto
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 40]
    lea rdx, [rel s_prototype]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    ; proto.constructor = cls (ES6 spec!)
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 40]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel s_constructor]
    mov ecx, 11
    mov r8, rsp
    call vm_hobj_set

.chk_ext:
    cmp dword [rbx + VM_TOK_KIND], KW_EXTENDS
    je .do_ext
    ; Base class (no extends): cls.__proto__ = Function.prototype
    cmp dword [rsp + 40], 0
    jl .expect_lbrace
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_PROTO_FN]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 40]
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    jmp .expect_lbrace
.do_ext:
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_postfix
    cmp dword [rbx + VM_SKIPPING], 0
    jne .expect_lbrace
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    je .ext_hobj
    cmp dword [rsp + VAL_TYPE], JVT_FN
    je .ext_fn
    cmp dword [rsp + VAL_TYPE], JVT_OBJ
    jne .expect_lbrace
    ; Extending built-in DOM class (e.g. HTMLElement, Element, Node): link proto.__proto__ = VM_PROTO_NODE
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_PROTO_NODE]
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    jmp .expect_lbrace
.ext_fn:
    ; Extending a regular constructor function (e.g. `class g extends ShadyDOM.Wrapper {}`):
    ; 1) cls.__super__ = Base (JVT_FN)
    mov rdi, rbx
    mov esi, [rsp + 40]
    lea rdx, [rel s_dunder_super]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    ; 2) Get Base's function expando HOBJ (which holds Base.prototype & static props)
    mov rdi, rbx
    mov esi, [rsp + VAL_DATA]
    call vm_get_fn_obj
    test eax, eax
    js .expect_lbrace
    mov [rsp + VAL_DATA], rax
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    ; cls.__proto__ = fn_obj
    mov rdi, rbx
    mov esi, [rsp + 40]
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    ; proto.__proto__ = Base.prototype
    mov esi, [rsp + VAL_DATA]
    mov rdi, rbx
    lea rdx, [rel s_prototype]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .expect_lbrace
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    jmp .expect_lbrace
.ext_hobj:
    ; cls.__super__ = Base
    mov rdi, rbx
    mov esi, [rsp + 40]
    lea rdx, [rel s_dunder_super]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    ; cls.__proto__ = Base (ES6 static inheritance: Sub.is, Sub.finalize, etc.)
    mov rdi, rbx
    mov esi, [rsp + 40]
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    ; Link proto.__proto__ = Base.prototype
    mov esi, [rsp + VAL_DATA]
    mov rdi, rbx
    lea rdx, [rel s_prototype]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .expect_lbrace
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set

.expect_lbrace:
    mov rdi, rbx
    mov esi, TOK_LBRACE
    call js_expect
    test eax, eax
    jz .done

.m_loop:
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rbx + VM_TOK_KIND], TOK_RBRACE
    je .m_end
    cmp dword [rbx + VM_TOK_KIND], TOK_EOF
    je .bad
    cmp dword [rbx + VM_TOK_KIND], TOK_SEMI
    jne .m_init_flags
    mov rdi, rbx
    call js_lex_next
    jmp .m_loop

.m_init_flags:
    mov dword [rsp + 72], 0     ; is_async
    mov dword [rsp + 76], 0     ; is_static
    mov dword [rsp + 80], 0     ; accessor_kind (0=none, 1=get, 2=set)

    ; Check 'static' modifier (identifier "static" followed by something other than '(' or '=' or ';')
    cmp dword [rbx + VM_TOK_KIND], TOK_IDENT
    jne .m_chk_async
    cmp qword [rbx + VM_TOK_LEN], 6
    jne .m_chk_async
    mov rdi, [rbx + VM_TOK_PTR]
    cmp dword [rdi], 'stat'
    jne .m_chk_async
    cmp word [rdi + 4], 'ic'
    jne .m_chk_async
    ; Save name in case static is actually a method named static()
    mov [rsp + 56], rdi
    mov qword [rsp + 64], 6
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], TOK_LPAREN
    je .m_after_name
    cmp dword [rbx + VM_TOK_KIND], TOK_ASSIGN
    je .m_after_name
    cmp dword [rbx + VM_TOK_KIND], TOK_SEMI
    je .m_after_name
    cmp dword [rbx + VM_TOK_KIND], TOK_RBRACE
    je .m_after_name
    cmp dword [rbx + VM_TOK_KIND], TOK_LBRACE
    jne .m_mark_static
    ; ES2022 static { ... } initialization block -> execute/skip block
    mov rdi, rbx
    call js_parse_stmt
    jmp .m_loop
.m_mark_static:
    mov dword [rsp + 76], 1

.m_chk_async:
    cmp dword [rbx + VM_TOK_KIND], KW_ASYNC
    jne .m_chk_getset
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 56], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 64], rax
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], TOK_LPAREN
    je .m_after_name
    cmp dword [rbx + VM_TOK_KIND], TOK_ASSIGN
    je .m_after_name
    cmp dword [rbx + VM_TOK_KIND], TOK_SEMI
    je .m_after_name
    mov dword [rsp + 72], 1

.m_chk_getset:
    cmp dword [rbx + VM_TOK_KIND], TOK_IDENT
    jne .m_chk_gen
    cmp qword [rbx + VM_TOK_LEN], 3
    jne .m_chk_gen
    mov rdi, [rbx + VM_TOK_PTR]
    mov r14d, 1
    cmp word [rdi], 'ge'
    jne .m_chk_set
    cmp byte [rdi + 2], 't'
    je .m_gs_peek
.m_chk_set:
    mov r14d, 2
    cmp word [rdi], 'se'
    jne .m_chk_gen
    cmp byte [rdi + 2], 't'
    jne .m_chk_gen
.m_gs_peek:
    mov [rsp + 56], rdi
    mov qword [rsp + 64], 3
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], TOK_LPAREN
    je .m_after_name
    cmp dword [rbx + VM_TOK_KIND], TOK_ASSIGN
    je .m_after_name
    cmp dword [rbx + VM_TOK_KIND], TOK_SEMI
    je .m_after_name
    cmp dword [rbx + VM_TOK_KIND], TOK_RBRACE
    je .m_after_name
    mov [rsp + 80], r14d

.m_chk_gen:
    cmp dword [rbx + VM_TOK_KIND], TOK_STAR
    jne .m_name
    mov rdi, rbx
    call js_lex_next

.m_name:
    mov eax, [rbx + VM_TOK_KIND]
    cmp eax, TOK_LBRACK
    je .m_comp_name
    cmp eax, TOK_IDENT
    je .m_got_name
    cmp eax, TOK_STR
    je .m_got_name
    cmp eax, TOK_INT
    je .m_got_num_name
    cmp eax, KW_LET
    jb .bad
    cmp eax, KW_AWAIT
    jbe .m_got_name
    cmp eax, KW_DO
    jb .bad
    cmp eax, KW_VOID
    ja .bad
.m_got_name:
    mov rax, [rbx + VM_TOK_PTR]
    mov [rsp + 56], rax
    mov rax, [rbx + VM_TOK_LEN]
    mov [rsp + 64], rax
    mov rdi, rbx
    call js_lex_next
    jmp .m_after_name
.m_got_num_name:
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov rax, [rbx + VM_TOK_INT]
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 56]
    lea rcx, [rsp + 64]
    call val_to_str
    mov rdi, rbx
    call js_lex_next
    jmp .m_after_name
.m_comp_name:
    mov rdi, rbx
    call js_lex_next            ; consume '['
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
    mov rdi, rbx
    mov esi, TOK_RBRACK
    call js_expect
    test eax, eax
    jz .done
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 56]
    lea rcx, [rsp + 64]
    call val_to_str

.m_after_name:
    cmp dword [rbx + VM_TOK_KIND], TOK_LPAREN
    je .m_method
    ; ES2022 Class Field: name [= expr] [;]
    mov rdi, rsp
    call val_set_null
    cmp dword [rbx + VM_TOK_KIND], TOK_ASSIGN
    jne .m_field_store
    mov rdi, rbx
    call js_lex_next
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
.m_field_store:
    cmp dword [rbx + VM_TOK_KIND], TOK_SEMI
    jne .m_field_no_semi
    mov rdi, rbx
    call js_lex_next
.m_field_no_semi:
    cmp dword [rbx + VM_SKIPPING], 0
    jne .m_loop
    cmp dword [rsp + 76], 0     ; static field -> store on cls
    je .m_loop
    mov rdi, rbx
    mov esi, [rsp + 40]
    mov rdx, [rsp + 56]
    mov rcx, [rsp + 64]
    mov r8, rsp
    call vm_hobj_set
    jmp .m_loop

.m_method:
    ; Parse method as function literal starting at '('
    mov rdi, rbx
    mov rsi, rsp
    xor edx, edx
    call js_parse_func_lit
    cmp dword [rbx + VM_ERROR], 0
    jne .done
    cmp dword [rbx + VM_SKIPPING], 0
    jne .m_loop
    cmp dword [rsp + VAL_TYPE], JVT_FN
    jne .m_loop

    ; Record 1-indexed [[HomeObject]] class id on method/ctor/accessor for super() & super.method()!
    mov eax, [rsp + VAL_DATA]
    imul rax, FN_SIZE
    mov ecx, [rsp + 40]
    inc ecx
    mov [rbx + VM_FUNCS_OFF + rax + FN_HOME_CLS], ecx

    cmp dword [rsp + 72], 0
    je .m_store
    or dword [rbx + VM_FUNCS_OFF + rax + FN_FLAGS], FN_FLAG_ASYNC

.m_store:
    ; Target object: static -> cls_id, instance -> proto_id
    mov r14d, [rsp + 48]
    cmp dword [rsp + 76], 0
    je .m_chk_ctor
    mov r14d, [rsp + 40]
    jmp .m_chk_acc
.m_chk_ctor:
    cmp dword [rsp + 80], 0
    jne .m_chk_acc
    mov rdi, [rsp + 56]
    mov rsi, [rsp + 64]
    lea rdx, [rel s_constructor]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .m_chk_acc
    mov rdi, rbx
    mov esi, [rsp + 40]
    lea rdx, [rel s_dunder_ctor]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_set
    jmp .m_loop

.m_chk_acc:
    cmp dword [rsp + 80], 0
    je .m_set_plain
    ; Accessor (get/set): merge with existing JVT_ACCESSOR if present!
    mov r15d, [rsp + VAL_DATA]  ; fn_idx
    sub rsp, 24
    mov rdi, rbx
    mov esi, r14d
    mov rdx, [rsp + 24 + 56]
    mov rcx, [rsp + 24 + 64]
    mov r8, rsp
    call vm_hobj_get_raw
    test eax, eax
    jz .m_acc_new
    cmp dword [rsp + VAL_TYPE], JVT_ACCESSOR
    je .m_acc_upd
.m_acc_new:
    mov dword [rsp + VAL_TYPE], JVT_ACCESSOR
    mov dword [rsp + VAL_DATA], -1
    mov dword [rsp + VAL_DATA + 4], -1
    mov qword [rsp + VAL_LEN], 0
.m_acc_upd:
    cmp dword [rsp + 24 + 80], 1
    jne .m_acc_s
    mov [rsp + VAL_DATA], r15d
    jmp .m_acc_wr
.m_acc_s:
    mov [rsp + VAL_DATA + 4], r15d
.m_acc_wr:
    mov rdi, rbx
    mov esi, r14d
    mov rdx, [rsp + 24 + 56]
    mov rcx, [rsp + 24 + 64]
    mov r8, rsp
    call vm_hobj_set
    add rsp, 24
    jmp .m_loop

.m_set_plain:
    mov rdi, rbx
    mov esi, r14d
    mov rdx, [rsp + 56]
    mov rcx, [rsp + 64]
    mov r8, rsp
    call vm_hobj_set
    jmp .m_loop

.m_end:
    mov rdi, rbx
    call js_lex_next            ; consume '}'
    cmp dword [rbx + VM_SKIPPING], 0
    jne .done
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 40]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, [rsp + 88]
    test rdi, rdi
    jz .m_decl_stmt
    mov rsi, rsp
    call val_copy
    jmp .done
.m_decl_stmt:
    mov rdi, rbx
    mov rsi, [rsp + 24]
    mov rdx, [rsp + 32]
    mov rcx, rsp
    call vm_decl_var
    jmp .done

.bad:
    mov rdi, rbx
    lea rsi, [rel err_unexpected]
    call vm_set_error
.done:
    add rsp, 104
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; vm_instantiate_class(rdi=vm, rsi=pf, rdx=out_val)
vm_instantiate_class:
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=saved_this, [rsp+24..47]=tmp_val, [rsp+48..71]=ctor_val, [rsp+72]=saved_ctor, [rsp+80]=inst_id
    sub rsp, 96
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    mov r14d, [r12 + PF_OBJ + VAL_DATA] ; cls_id
    cmp r14d, VM_MAX_OBJS
    jae .done
    imul rax, r14, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rax + HOBJ_FLAGS], OBJF_CLASS
    jz .done

    ; Allocate instance HOBJ
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r15d, eax               ; inst_id
    mov [rsp + 80], eax

    ; Link inst.__proto__ = cls.prototype
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_prototype]
    mov ecx, 9
    lea r8, [rsp + 24]
    call vm_hobj_get
    test eax, eax
    jz .find_ctor
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    lea r8, [rsp + 24]
    call vm_hobj_set

.find_ctor:
    ; Walk cls -> __super__ chain (max 32 levels) with raw lookup so VM_CUR_CTOR = exact owning class!
    mov eax, r14d
    mov r9d, 32
.fc_l:
    push rax
    push r9
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_dunder_ctor]
    mov ecx, 8
    lea r8, [rsp + 16 + 48]
    call vm_hobj_get_raw
    pop r9
    pop rcx
    test eax, eax
    jnz .run_ctor
    dec r9d
    jz .ret_inst
    push r9
    mov rdi, rbx
    mov esi, ecx
    lea rdx, [rel s_dunder_super]
    mov ecx, 9
    lea r8, [rsp + 8 + 24]
    call vm_hobj_get_raw
    pop r9
    test eax, eax
    jz .ret_inst
    cmp dword [rsp + 24 + VAL_TYPE], JVT_FN
    jne .fc_chk_hobj
    ; Derived class with no own constructor extending a regular constructor function (e.g. ShadyDOM.Wrapper)!
    lea rdi, [rsp + 48]
    lea rsi, [rsp + 24]
    call val_copy
    mov ecx, r14d
    jmp .run_ctor
.fc_chk_hobj:
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    jne .ret_inst
    mov eax, [rsp + 24 + VAL_DATA]
    jmp .fc_l

.run_ctor:
    cmp dword [rsp + 48 + VAL_TYPE], JVT_FN
    jne .ret_inst
    ; Save VM_THIS_VAL, VM_CUR_CTOR & VM_NEW_TARGET
    mov rdi, rsp
    lea rsi, [rbx + VM_THIS_VAL]
    call val_copy
    mov eax, [rbx + VM_CUR_CTOR]
    mov [rsp + 72], eax
    mov eax, [rbx + VM_NEW_TARGET]
    mov [rsp + 76], eax

    ; Bind this = inst, VM_CUR_CTOR = cls_id (ecx), VM_NEW_TARGET = derived class (r14d)
    mov dword [rbx + VM_THIS_VAL + VAL_TYPE], JVT_HOBJ
    mov [rbx + VM_THIS_VAL + VAL_DATA], r15
    mov qword [rbx + VM_THIS_VAL + VAL_LEN], 0
    mov [rbx + VM_CUR_CTOR], ecx
    mov [rbx + VM_NEW_TARGET], r14d

    mov rdi, rbx
    mov esi, [rsp + 48 + VAL_DATA]
    lea rdx, [r12 + PF_ARGS]
    mov ecx, [r12 + PF_ARGC]
    lea r8, [rsp + 24]
    call js_call_fn

    ; Restore VM_THIS_VAL, VM_CUR_CTOR & VM_NEW_TARGET
    lea rdi, [rbx + VM_THIS_VAL]
    mov rsi, rsp
    call val_copy
    mov eax, [rsp + 72]
    mov [rbx + VM_CUR_CTOR], eax
    mov eax, [rsp + 76]
    mov [rbx + VM_NEW_TARGET], eax
    ; ES6 spec: if constructor explicitly returns an object/fn/arr/node, return that!
    mov eax, [rsp + 24 + VAL_TYPE]
    cmp eax, JVT_HOBJ
    je .ret_ctor_obj
    cmp eax, JVT_ARR
    je .ret_ctor_obj
    cmp eax, JVT_NODE
    je .ret_ctor_obj
    cmp eax, JVT_FN
    jne .ret_inst
.ret_ctor_obj:
    mov rdi, r13
    lea rsi, [rsp + 24]
    call val_copy
    jmp .done

.ret_inst:
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 80]
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0

.done:
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_instantiate_fn(rdi=vm, rsi=pf, rdx=out_val)
; Handles `new Fn(args...)` for classic function constructors!
vm_instantiate_fn:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 56                 ; [rsp..23]=saved_this, [rsp+24..47]=ret_tmp
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax

    ; Link inst.__proto__ = fn.prototype (CRITICAL for Preact & React 18 constructors!)
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    call vm_get_fn_obj
    test eax, eax
    js .ifn_call
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_prototype]
    mov ecx, 9
    lea r8, [rsp + 24]
    call vm_hobj_get_raw
    test eax, eax
    jz .ifn_call
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    lea r8, [rsp + 24]
    call vm_hobj_set
.ifn_call:

    mov rdi, rsp
    lea rsi, [rbx + VM_THIS_VAL]
    call val_copy
    mov dword [rbx + VM_THIS_VAL + VAL_TYPE], JVT_HOBJ
    mov [rbx + VM_THIS_VAL + VAL_DATA], r14
    mov qword [rbx + VM_THIS_VAL + VAL_LEN], 0

    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [r12 + PF_ARGS]
    mov ecx, [r12 + PF_ARGC]
    lea r8, [rsp + 24]
    call js_call_fn

    lea rdi, [rbx + VM_THIS_VAL]
    mov rsi, rsp
    call val_copy

    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    je .ret_explicit
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    mov qword [r13 + VAL_LEN], 0
    jmp .done
.ret_explicit:
    mov rdi, r13
    lea rsi, [rsp + 24]
    call val_copy
.done:
    add rsp, 56
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_call_super(rdi=vm, rsi=out_val)
; Handles `super(args...)`, `super.method(args...)`, `super.prop`, static super, and `...spread`!
vm_call_super:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..383]=args[16], [rsp+384..407]=tmp1, [rsp+408..431]=tmp2, [rsp+432]=argc, [rsp+440]=saved_ctor
    sub rsp, 456
    mov rbx, rdi
    mov r12, rsi
    mov rdi, r12
    call val_set_null

    mov rdi, rbx
    call js_lex_next            ; consume 'super'

    ; Look up parent class from VM_CUR_CTOR.__super__ (RAW lookup only — never walk __proto__!)
    mov r13d, -1                ; super_cls_id
    mov eax, [rbx + VM_CUR_CTOR]
    test eax, eax
    js .parse_kind
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_dunder_super]
    mov ecx, 9
    lea r8, [rsp + 384]
    call vm_hobj_get_raw
    test eax, eax
    jz .parse_kind
    cmp dword [rsp + 384 + VAL_TYPE], JVT_HOBJ
    jne .parse_kind
    mov r13d, [rsp + 384 + VAL_DATA]

.parse_kind:
    cmp dword [rbx + VM_TOK_KIND], TOK_LPAREN
    je .super_ctor
    cmp dword [rbx + VM_TOK_KIND], TOK_DOT
    jne .done
    ; super.prop or super.method(args...)
    mov rdi, rbx
    call js_lex_next
    mov r14, [rbx + VM_TOK_PTR]
    mov r15, [rbx + VM_TOK_LEN]
    mov rdi, rbx
    call js_lex_next
    cmp dword [rbx + VM_TOK_KIND], TOK_LPAREN
    je .super_dot_call
    ; super.prop (property read without call!)
    cmp dword [rbx + VM_SKIPPING], 0
    jne .done
    test r13d, r13d
    js .done
    call .resolve_super_target  ; returns target HOBJ id in eax (or -1)
    test eax, eax
    js .done
    mov rdi, rbx
    mov esi, eax
    mov rdx, r14
    mov rcx, r15
    mov r8, r12
    call vm_hobj_get
    jmp .done

.super_dot_call:
    call .parse_sargs
    cmp dword [rbx + VM_SKIPPING], 0
    jne .done
    test r13d, r13d
    js .done
    call .resolve_super_target  ; returns target HOBJ id in eax (or -1)
    test eax, eax
    js .done
    mov rdi, rbx
    mov esi, eax
    mov rdx, r14
    mov rcx, r15
    lea r8, [rsp + 408]
    call vm_hobj_get
    test eax, eax
    jz .done
    cmp dword [rsp + 408 + VAL_TYPE], JVT_FN
    jne .done
    mov eax, [rbx + VM_CUR_CTOR]
    mov [rsp + 440], eax
    mov [rbx + VM_CUR_CTOR], r13d
    mov rdi, rbx
    mov esi, [rsp + 408 + VAL_DATA]
    mov rdx, rsp
    mov ecx, [rsp + 432]
    mov r8, r12
    call js_call_fn
    mov eax, [rsp + 440]
    mov [rbx + VM_CUR_CTOR], eax
    jmp .done

.super_ctor:
    call .parse_sargs
    cmp dword [rbx + VM_SKIPPING], 0
    jne .done
    ; Support super(...) when __super__ is a regular constructor JVT_FN!
    cmp dword [rsp + 384 + VAL_TYPE], JVT_FN
    jne .sc_cls
    mov rdi, rbx
    mov esi, [rsp + 384 + VAL_DATA]
    mov rdx, rsp
    mov ecx, [rsp + 432]
    mov r8, r12
    call js_call_fn
    jmp .done
.sc_cls:
    test r13d, r13d
    js .done
    ; Walk r13d -> __super__ (max 32 hops) with raw lookup to find exact owning class of __ctor__!
    mov eax, r13d
    mov r14d, 32
.sc_walk:
    push rax
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_dunder_ctor]
    mov ecx, 8
    lea r8, [rsp + 8 + 408]
    call vm_hobj_get_raw
    pop rcx                     ; cur_cls_id
    test eax, eax
    jnz .sc_found
    dec r14d
    jz .done
    mov rdi, rbx
    mov esi, ecx
    lea rdx, [rel s_dunder_super]
    mov ecx, 9
    lea r8, [rsp + 408]
    call vm_hobj_get_raw
    test eax, eax
    jz .done
    cmp dword [rsp + 408 + VAL_TYPE], JVT_FN
    jne .sc_nxt_h
    ; Inherited constructor is a regular JVT_FN
    mov rdi, rbx
    mov esi, [rsp + 408 + VAL_DATA]
    mov rdx, rsp
    mov ecx, [rsp + 432]
    mov r8, r12
    call js_call_fn
    jmp .done
.sc_nxt_h:
    cmp dword [rsp + 408 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov eax, [rsp + 408 + VAL_DATA]
    jmp .sc_walk
.sc_found:
    cmp dword [rsp + 408 + VAL_TYPE], JVT_FN
    jne .done
    mov eax, [rbx + VM_CUR_CTOR]
    mov [rsp + 440], eax
    mov [rbx + VM_CUR_CTOR], ecx
    mov rdi, rbx
    mov esi, [rsp + 408 + VAL_DATA]
    mov rdx, rsp
    mov ecx, [rsp + 432]
    mov r8, r12
    call js_call_fn
    mov eax, [rsp + 440]
    mov [rbx + VM_CUR_CTOR], eax
    jmp .done

; Helper: if `this` is a class ctor (OBJF_CLASS), return super_cls (r13d); else super_cls.prototype
.resolve_super_target:
    cmp dword [rbx + VM_THIS_VAL + VAL_TYPE], JVT_HOBJ
    jne .rst_proto
    mov eax, [rbx + VM_THIS_VAL + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .rst_proto
    imul rcx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_CLASS
    jz .rst_proto
    mov eax, r13d
    ret
.rst_proto:
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_prototype]
    mov ecx, 9
    lea r8, [rsp + 8 + 384]
    call vm_hobj_get
    test eax, eax
    jz .rst_none
    cmp dword [rsp + 8 + 384 + VAL_TYPE], JVT_HOBJ
    jne .rst_none
    mov eax, [rsp + 8 + 384 + VAL_DATA]
    ret
.rst_none:
    mov eax, -1
    ret

.parse_sargs:
    mov rdi, rbx
    call js_lex_next            ; consume '('
    mov qword [rsp + 8 + 432], 0
.psa_l:
    cmp dword [rbx + VM_ERROR], 0
    jne .psa_r
    cmp dword [rbx + VM_TOK_KIND], TOK_RPAREN
    je .psa_e
    cmp dword [rbx + VM_TOK_KIND], TOK_EOF
    je .psa_r
    cmp dword [rbx + VM_TOK_KIND], TOK_DOTDOTDOT
    jne .psa_norm
    mov rdi, rbx
    call js_lex_next
    sub rsp, 32
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
    cmp dword [rbx + VM_SKIPPING], 0
    jne .psa_sp_e
    cmp dword [rsp + VAL_TYPE], JVT_ARR
    je .psa_sp_have_arr
    ; General spread in super(...arguments) / super(...iterable)
    mov rdi, rbx
    mov esi, 4
    call vm_harr_new
    test eax, eax
    js .psa_sp_e
    mov r8d, eax
    push r8
    mov rdi, rbx
    mov esi, r8d
    lea rdx, [rsp + 8]
    call vm_harr_push_spread
    pop r8
    jmp .psa_sp_from_r8
.psa_sp_have_arr:
    mov r8d, [rsp + VAL_DATA]
.psa_sp_from_r8:
    shl r8, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r9d, [r11 +  r8 + HARR_LEN]
    pop r11
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r10, [r11 +  r8 + HARR_DATA]
    pop r11
    xor ecx, ecx
.psa_sp_l:
    cmp ecx, r9d
    jae .psa_sp_e
    mov rax, [rsp + 32 + 8 + 432]
    cmp rax, FN_MAX_PARAMS
    jae .psa_sp_e
    imul rdx, rax, VAL_SIZE
    imul r11, rcx, VAL_SIZE
    push rcx
    push r9
    push r10
    lea rdi, [rsp + 24 + 32 + 8 + rdx]
    lea rsi, [r10 + r11]
    call val_copy
    pop r10
    pop r9
    pop rcx
    inc qword [rsp + 32 + 8 + 432]
    inc ecx
    jmp .psa_sp_l
.psa_sp_e:
    add rsp, 32
    jmp .psa_c
.psa_norm:
    mov rax, [rsp + 8 + 432]
    cmp rax, FN_MAX_PARAMS
    jae .psa_skip
    imul rcx, rax, VAL_SIZE
    lea rsi, [rsp + 8 + rcx]
    mov rdi, rbx
    call js_parse_assign
    inc qword [rsp + 8 + 432]
    jmp .psa_c
.psa_skip:
    sub rsp, 24
    mov rdi, rbx
    mov rsi, rsp
    call js_parse_assign
    add rsp, 24
.psa_c:
    cmp dword [rbx + VM_TOK_KIND], TOK_COMMA
    jne .psa_l
    mov rdi, rbx
    call js_lex_next
    jmp .psa_l
.psa_e:
    mov rdi, rbx
    call js_lex_next
.psa_r:
    ret

.done:
    add rsp, 456
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Map & Set Methods
; ============================================================================

; vm_exec_map_method(rdi=vm, rsi=pf, rdx=out_val, rcx=hobj_ptr)
vm_exec_map_method:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx                ; HOBJ*
    mov r15d, [r14 + HOBJ_EXTRA] ; keys arr_id
    mov [rsp], r15d
    mov eax, [r14 + HOBJ_EXTRA2] ; vals arr_id
    mov [rsp + 4], eax

    ; .set(k, v)
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_set]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .m_get
    cmp qword [r12 + PF_ARGC], 2
    jb .ret_self
    ; Search existing key
    mov eax, [rsp]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r8, [r11 +  rax]
    pop r11
    xor r9d, r9d
.ms_find:
    cmp r9d, [r8 + HARR_LEN]
    jae .ms_add
    imul rax, r9, VAL_SIZE
    mov rdi, [r8 + HARR_DATA]
    add rdi, rax
    lea rsi, [r12 + PF_ARGS]
    push r8
    push r9
    call vm_val_eq
    pop r9
    pop r8
    test eax, eax
    jnz .ms_upd
    inc r9d
    jmp .ms_find
.ms_upd:
    mov rdi, rbx
    mov esi, [rsp + 4]
    mov edx, r9d
    lea rcx, [r12 + PF_ARGS + VAL_SIZE]
    call vm_harr_set
    jmp .ret_self
.ms_add:
    mov rdi, rbx
    mov esi, [rsp]
    lea rdx, [r12 + PF_ARGS]
    call vm_harr_push
    mov rdi, rbx
    mov esi, [rsp + 4]
    lea rdx, [r12 + PF_ARGS + VAL_SIZE]
    call vm_harr_push
.ret_self:
    mov rdi, r13
    lea rsi, [r12 + PF_OBJ]
    call val_copy
    jmp .done

.m_get:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_get]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .m_has
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    mov eax, [rsp]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r8, [r11 +  rax]
    pop r11
    xor r9d, r9d
.mg_l:
    cmp r9d, [r8 + HARR_LEN]
    jae .done
    imul rax, r9, VAL_SIZE
    mov rdi, [r8 + HARR_DATA]
    add rdi, rax
    lea rsi, [r12 + PF_ARGS]
    push r8
    push r9
    call vm_val_eq
    pop r9
    pop r8
    test eax, eax
    jnz .mg_hit
    inc r9d
    jmp .mg_l
.mg_hit:
    mov rdi, rbx
    mov esi, [rsp + 4]
    mov edx, r9d
    mov rcx, r13
    call vm_harr_get
    jmp .done

.m_has:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_has]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .m_del
    xor r10d, r10d
    cmp qword [r12 + PF_ARGC], 1
    jb .mh_ret
    mov eax, [rsp]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r8, [r11 +  rax]
    pop r11
    xor r9d, r9d
.mh_l:
    cmp r9d, [r8 + HARR_LEN]
    jae .mh_ret
    imul rax, r9, VAL_SIZE
    mov rdi, [r8 + HARR_DATA]
    add rdi, rax
    lea rsi, [r12 + PF_ARGS]
    push r8
    push r9
    call vm_val_eq
    pop r9
    pop r8
    test eax, eax
    jnz .mh_yes
    inc r9d
    jmp .mh_l
.mh_yes:
    mov r10d, 1
.mh_ret:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], r10
    jmp .done

.m_del:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_delete]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .m_clr
    xor r10d, r10d
    cmp qword [r12 + PF_ARGC], 1
    jb .md_ret
    mov eax, [rsp]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r8, [r11 +  rax]
    pop r11
    xor r9d, r9d
.md_l:
    cmp r9d, [r8 + HARR_LEN]
    jae .md_ret
    imul rax, r9, VAL_SIZE
    mov rdi, [r8 + HARR_DATA]
    add rdi, rax
    lea rsi, [r12 + PF_ARGS]
    push r8
    push r9
    call vm_val_eq
    pop r9
    pop r8
    test eax, eax
    jnz .md_rm
    inc r9d
    jmp .md_l
.md_rm:
    mov r10d, 1
    ; Shift elements [r9+1..len-1] left by 1 in both keys & vals
    mov ecx, [r8 + HARR_LEN]
    dec ecx
    mov [r8 + HARR_LEN], ecx
    mov eax, [rsp + 4]
    shl rax, 5
    mov r11, [rbx + VM_ARRS_PTR]
    lea r11, [r11 + rax]
    mov [r11 + HARR_LEN], ecx
.md_sh:
    cmp r9d, ecx
    jae .md_ret
    lea edx, [r9d + 1]
    imul rax, r9, VAL_SIZE
    imul r15, rdx, VAL_SIZE
    push rcx
    push r8
    push r9
    push r10
    push r11
    mov rdi, [r8 + HARR_DATA]
    add rdi, rax
    mov rsi, [r8 + HARR_DATA]
    add rsi, r15
    call val_copy
    mov r11, [rsp]
    mov r9, [rsp + 16]
    lea edx, [r9d + 1]
    imul rax, r9, VAL_SIZE
    imul r15, rdx, VAL_SIZE
    mov rdi, [r11 + HARR_DATA]
    add rdi, rax
    mov rsi, [r11 + HARR_DATA]
    add rsi, r15
    call val_copy
    pop r11
    pop r10
    pop r9
    pop r8
    pop rcx
    inc r9d
    jmp .md_sh
.md_ret:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], r10
    jmp .done

.m_clr:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_clear]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .m_foreach
    mov eax, [rsp]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov dword [r11 +  rax + HARR_LEN], 0
    pop r11
    mov eax, [rsp + 4]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov dword [r11 +  rax + HARR_LEN], 0
    pop r11
    jmp .done

.m_foreach:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_forEach]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .done
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    mov eax, [rsp]              ; keys arr_id
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r14d, [r11 +  rax + HARR_LEN]
    pop r11
    xor r15d, r15d
    sub rsp, 112                ; [rsp..71]=args[3], [rsp+72..95]=ret
.mfe_l:
    cmp r15d, r14d
    jae .mfe_d
    cmp dword [rbx + VM_ERROR], 0
    jne .mfe_d
    mov rdi, rbx
    mov esi, [rsp + 112 + 4]    ; vals arr_id
    mov edx, r15d
    mov rcx, rsp                ; arg0 = val
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 112 + 0]    ; keys arr_id
    mov edx, r15d
    lea rcx, [rsp + VAL_SIZE]   ; arg1 = key
    call vm_harr_get
    lea rdi, [rsp + VAL_SIZE*2] ; arg2 = map
    lea rsi, [r12 + PF_OBJ]
    call val_copy
    xor edx, edx
    cmp qword [r12 + PF_ARGC], 2
    jb .mfe_c
    lea rdx, [r12 + PF_ARGS + VAL_SIZE]
.mfe_c:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    mov rcx, rsp
    mov r8d, 3
    lea r9, [rsp + 72]
    call js_call_val
    inc r15d
    jmp .mfe_l
.mfe_d:
    add rsp, 112

.done:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_exec_set_method(rdi=vm, rsi=pf, rdx=out_val, rcx=hobj_ptr)
vm_exec_set_method:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14d, [rcx + HOBJ_EXTRA] ; items arr_id

    ; .add(v)
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_add]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .s_has
    cmp qword [r12 + PF_ARGC], 1
    jb .ret_self
    mov rax, r14
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r8, [r11 +  rax]
    pop r11
    xor r9d, r9d
.sa_l:
    cmp r9d, [r8 + HARR_LEN]
    jae .sa_push
    imul rax, r9, VAL_SIZE
    mov rdi, [r8 + HARR_DATA]
    add rdi, rax
    lea rsi, [r12 + PF_ARGS]
    push r8
    push r9
    call vm_val_eq
    pop r9
    pop r8
    test eax, eax
    jnz .ret_self
    inc r9d
    jmp .sa_l
.sa_push:
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [r12 + PF_ARGS]
    call vm_harr_push
.ret_self:
    mov rdi, r13
    lea rsi, [r12 + PF_OBJ]
    call val_copy
    jmp .done

.s_has:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_has]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .s_del
    xor r10d, r10d
    cmp qword [r12 + PF_ARGC], 1
    jb .sh_ret
    mov rax, r14
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r8, [r11 +  rax]
    pop r11
    xor r9d, r9d
.sh_l:
    cmp r9d, [r8 + HARR_LEN]
    jae .sh_ret
    imul rax, r9, VAL_SIZE
    mov rdi, [r8 + HARR_DATA]
    add rdi, rax
    lea rsi, [r12 + PF_ARGS]
    push r8
    push r9
    call vm_val_eq
    pop r9
    pop r8
    test eax, eax
    jnz .sh_yes
    inc r9d
    jmp .sh_l
.sh_yes:
    mov r10d, 1
.sh_ret:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], r10
    jmp .done

.s_del:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_delete]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .s_clr
    xor r10d, r10d
    cmp qword [r12 + PF_ARGC], 1
    jb .sd_ret
    mov rax, r14
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r8, [r11 +  rax]
    pop r11
    xor r9d, r9d
.sd_l:
    cmp r9d, [r8 + HARR_LEN]
    jae .sd_ret
    imul rax, r9, VAL_SIZE
    mov rdi, [r8 + HARR_DATA]
    add rdi, rax
    lea rsi, [r12 + PF_ARGS]
    push r8
    push r9
    call vm_val_eq
    pop r9
    pop r8
    test eax, eax
    jnz .sd_rm
    inc r9d
    jmp .sd_l
.sd_rm:
    mov r10d, 1
    mov ecx, [r8 + HARR_LEN]
    dec ecx
    mov [r8 + HARR_LEN], ecx
.sd_sh:
    cmp r9d, ecx
    jae .sd_ret
    lea edx, [r9d + 1]
    imul rax, r9, VAL_SIZE
    imul r15, rdx, VAL_SIZE
    push rcx
    push r8
    push r9
    push r10
    mov rdi, [r8 + HARR_DATA]
    add rdi, rax
    mov rsi, [r8 + HARR_DATA]
    add rsi, r15
    call val_copy
    pop r10
    pop r9
    pop r8
    pop rcx
    inc r9d
    jmp .sd_sh
.sd_ret:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], r10
    jmp .done

.s_clr:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_clear]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .s_foreach
    mov rax, r14
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov dword [r11 +  rax + HARR_LEN], 0
    pop r11
    jmp .done

.s_foreach:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_forEach]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .done
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    mov rax, r14
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov eax, [r11 +  rax + HARR_LEN]
    pop r11
    push rax                    ; [rsp] = len
    sub rsp, 112                ; [rsp..71]=args[3], [rsp+72..95]=ret
    xor r15d, r15d
.sfe_l:
    cmp r15d, [rsp + 112]
    jae .sfe_d
    cmp dword [rbx + VM_ERROR], 0
    jne .sfe_d
    mov rdi, rbx
    mov esi, r14d
    mov edx, r15d
    mov rcx, rsp                ; arg0 = val
    call vm_harr_get
    lea rdi, [rsp + VAL_SIZE]   ; arg1 = val
    mov rsi, rsp
    call val_copy
    lea rdi, [rsp + VAL_SIZE*2] ; arg2 = set
    lea rsi, [r12 + PF_OBJ]
    call val_copy
    xor edx, edx
    cmp qword [r12 + PF_ARGC], 2
    jb .sfe_c
    lea rdx, [r12 + PF_ARGS + VAL_SIZE]
.sfe_c:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    mov rcx, rsp
    mov r8d, 3
    lea r9, [rsp + 72]
    call js_call_val
    inc r15d
    jmp .sfe_l
.sfe_d:
    add rsp, 120

.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Typed Arrays Constructor: vm_exec_typed_ctor(rdi=vm, rsi=pf, rdx=out_val, ecx=kind)
; kind: 0=Uint8Array (1B), 1=Int32Array (4B), 2=Float64Array (8B)
; Supports: (len), (ArrayBuffer[, byteOff, len]), (JVT_BYTES[, off, len]), (JVT_ARR)
; ============================================================================
vm_exec_typed_ctor:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14d, ecx               ; kind (0, 1, 2) -> shift = 0, 2, 3
    cmp qword [r12 + PF_ARGC], 1
    jb .done

    ; Check ArrayBuffer argument
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .chk_bytes
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rcx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_ARRAYBUF
    jz .done
    mov r8, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]   ; data ptr
    mov r9, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2]  ; byteLength
    jmp .view_buf

.chk_bytes:
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_BYTES
    jne .chk_arr
    mov r8, [r12 + PF_ARGS + VAL_DATA]
    mov r9, [r12 + PF_ARGS + VAL_LEN]
.view_buf:
    xor r10, r10
    cmp qword [r12 + PF_ARGC], 2
    jb .vb_ok
    push r8
    push r9
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    pop r9
    pop r8
    mov r10, rax
    test r10, r10
    jns .vb_o
    xor r10, r10
.vb_o:
    cmp r10, r9
    cmova r10, r9
    sub r9, r10
    cmp qword [r12 + PF_ARGC], 3
    jb .vb_ok
    push r8
    push r9
    push r10
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 2]
    call val_to_int
    pop r10
    pop r9
    pop r8
    test rax, rax
    js .vb_ok
    cmp r14d, 1
    je .vb_sh4
    cmp r14d, 3
    je .vb_sh4
    cmp r14d, 2
    jne .vb_lchk
    shl rax, 3
    jmp .vb_lchk
.vb_sh4:
    shl rax, 2
.vb_lchk:
    cmp rax, r9
    cmovb r9, rax
.vb_ok:
    mov dword [r13 + VAL_TYPE], JVT_BYTES
    mov [r13 + VAL_EXTRA], r14d
    lea rax, [r8 + r10]
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r9
    jmp .done

.chk_arr:
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    jne .from_len
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .done
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r15d, [r11 +  rax + HARR_LEN] ; elem count
    pop r11
    mov r8, r15
    cmp r14d, 1
    je .fa_sh4
    cmp r14d, 3
    je .fa_sh4
    cmp r14d, 2
    jne .fa_alloc
    shl r8, 3
    jmp .fa_alloc
.fa_sh4:
    shl r8, 2
.fa_alloc:
    mov rsi, r8
    test rsi, rsi
    jnz .fa_szok
    mov esi, 8
.fa_szok:
    push r8
    mov rdi, rbx
    call vm_arena_alloc
    pop r8
    test rax, rax
    jz .done
    mov r9, rax                 ; dst ptr
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r10, [r11 +  rax + HARR_DATA]
    pop r11
    xor r11d, r11d
.fa_cp:
    cmp r11d, r15d
    jae .fa_ret
    imul rcx, r11, VAL_SIZE
    lea rdi, [r10 + rcx]
    push r8
    push r9
    push r10
    push r11
    cmp r14d, 2
    je .fa_f64
    cmp r14d, 3
    je .fa_f32
    call val_to_int
    pop r11
    pop r10
    pop r9
    pop r8
    cmp r14d, 1
    je .fa_i32
    mov [r9 + r11], al
    jmp .fa_n
.fa_i32:
    mov [r9 + r11 * 4], eax
    jmp .fa_n
.fa_f32:
    call val_to_f64
    pop r11
    pop r10
    pop r9
    pop r8
    cvtsd2ss xmm0, xmm0
    movss [r9 + r11 * 4], xmm0
    jmp .fa_n
.fa_f64:
    call val_to_f64
    pop r11
    pop r10
    pop r9
    pop r8
    movsd [r9 + r11 * 8], xmm0
.fa_n:
    inc r11d
    jmp .fa_cp
.fa_ret:
    mov dword [r13 + VAL_TYPE], JVT_BYTES
    mov [r13 + VAL_EXTRA], r14d
    mov [r13 + VAL_DATA], r9
    mov [r13 + VAL_LEN], r8
    jmp .done

.from_len:
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    cmp rax, 1
    jl .done
    cmp r14d, 1
    je .fl_sh4
    cmp r14d, 3
    je .fl_sh4
    cmp r14d, 2
    jne .fl_cap
    shl rax, 3
    jmp .fl_cap
.fl_sh4:
    shl rax, 2
.fl_cap:
    cmp rax, 16777216
    ja .done
    mov r15, rax                ; byteLength
    cmp r15, 16384
    ja .fl_mm
    mov rdi, rbx
    mov rsi, r15
    call vm_arena_alloc
    test rax, rax
    jz .done
    push rax
    mov rdi, rax
    mov rsi, r15
    call mem_zero
    pop rax
    jmp .fl_ret
.fl_mm:
    mov rdi, rbx
    mov rsi, r15
    call vm_mmap_alloc
    test rax, rax
    jz .done
.fl_ret:
    mov dword [r13 + VAL_TYPE], JVT_BYTES
    mov [r13 + VAL_EXTRA], r14d
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r15

.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; RegExp Integration (wired directly to src/js/regex.asm)
; ============================================================================

; vm_regexp_new(rdi=vm, rsi=pat_ptr, rdx=pat_len, ecx=flags_mask, r8=out_val)
vm_regexp_new:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14d, ecx
    mov r15, r8

    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call vm_arena_strdup
    mov [rsp + 24], rax         ; dup pat ptr

    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov [rsp + 32], eax         ; obj_id
    imul rcx, rax, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_REGEXP
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r14

    ; Set .source = pat
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov rax, [rsp + 24]
    mov [rsp + VAL_DATA], rax
    mov [rsp + VAL_LEN], r13
    mov rdi, rbx
    mov esi, [rsp + 32]
    lea rdx, [rel s_source]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set

    ; Build canonical flags string ("g", "i", "m", "s", "u", "y")
    xor ecx, ecx
    test r14d, 2
    jz .rf_i
    mov byte [rsp + 40 + rcx], 'g'
    inc ecx
.rf_i:
    test r14d, 1
    jz .rf_m
    mov byte [rsp + 40 + rcx], 'i'
    inc ecx
.rf_m:
    test r14d, 4
    jz .rf_s
    mov byte [rsp + 40 + rcx], 'm'
    inc ecx
.rf_s:
    test r14d, 8
    jz .rf_u
    mov byte [rsp + 40 + rcx], 's'
    inc ecx
.rf_u:
    test r14d, 32
    jz .rf_y
    mov byte [rsp + 40 + rcx], 'u'
    inc ecx
.rf_y:
    test r14d, 16
    jz .rf_set
    mov byte [rsp + 40 + rcx], 'y'
    inc ecx
.rf_set:
    mov byte [rsp + 40 + rcx], 0
    push rcx
    mov rdi, rbx
    lea rsi, [rsp + 8 + 40]
    mov rdx, rcx
    call vm_arena_strdup
    pop rcx
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov [rsp + VAL_LEN], rcx
    mov rdi, rbx
    mov esi, [rsp + 32]
    lea rdx, [rel s_flags]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_set

    ; Set .lastIndex = 0, .global, .ignoreCase, .multiline, .sticky
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov qword [rsp + VAL_DATA], 0
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 32]
    lea rdx, [rel s_lastIndex]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set

    mov dword [rsp + VAL_TYPE], JVT_BOOL
    xor eax, eax
    test r14d, 2
    setnz al
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp + 32]
    lea rdx, [rel s_global]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set

    xor eax, eax
    test r14d, 1
    setnz al
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp + 32]
    lea rdx, [rel s_ignoreCase]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_set

    xor eax, eax
    test r14d, 4
    setnz al
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp + 32]
    lea rdx, [rel s_multiline]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set

    xor eax, eax
    test r14d, 16
    setnz al
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp + 32]
    lea rdx, [rel s_sticky]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set

    mov dword [r15 + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 32]
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0

.done:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_exec_regexp_method(rdi=vm, rsi=pf, rdx=out_val, rcx=hobj_ptr)
vm_exec_regexp_method:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=src_val, [rsp+24]=sp, [rsp+32]=sl, [rsp+40]=last_idx, [rsp+48]=st_out, [rsp+52]=en_out
    ; [rsp+56..87]=starts[8], [rsp+88..119]=ends[8], [rsp+120]=arr_id, [rsp+124]=grp_cnt, [rsp+128..151]=tmp_val
    sub rsp, 160
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx

    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_test]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .re_do_test
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_exec]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .done

    ; RegExp.prototype.exec(str) -> match array (with captures, .index, .input) or null!
    mov rdi, r13
    call val_set_js_null
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_source]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .done
    lea rax, [rel s_kw_undefined]
    mov [rsp + 24], rax
    mov qword [rsp + 32], 9
    cmp qword [r12 + PF_ARGC], 1
    jb .re_exec_li
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 24]
    lea rcx, [rsp + 32]
    call val_to_str
.re_exec_li:
    mov qword [rsp + 40], 0
    mov r15, [r14 + HOBJ_EXTRA] ; flags
    test r15d, (2 | 16)         ; global 'g' or sticky 'y'?
    jz .re_exec_go
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_lastIndex]
    mov ecx, 9
    lea r8, [rsp + 128]
    call vm_hobj_get
    test eax, eax
    jz .re_exec_go
    lea rdi, [rsp + 128]
    call val_to_int
    test rax, rax
    js .re_exec_go
    mov [rsp + 40], rax
    cmp rax, [rsp + 32]
    ja .re_exec_reset_li
.re_exec_go:
    mov r10, [rsp + 40]         ; last_idx
    lea rax, [rsp + 52]         ; &en_out
    push rax
    mov rdi, [rsp + 8 + VAL_DATA]
    mov esi, [rsp + 8 + VAL_LEN]
    mov rdx, r15
    mov rcx, [rsp + 8 + 24]
    add rcx, r10
    mov r8, [rsp + 8 + 32]
    sub r8, r10
    lea r9, [rsp + 8 + 48]      ; &st_out
    call regex_find
    add rsp, 8
    test eax, eax
    jz .re_exec_reset_li
    ; If sticky 'y' (bit 4), match MUST start at offset 0 of slice!
    test r15d, 16
    jz .re_exec_hit
    cmp dword [rsp + 48], 0
    jne .re_exec_reset_li
.re_exec_hit:
    ; Update re.lastIndex = en_out + last_idx if g or y
    mov r10, [rsp + 40]
    test r15d, (2 | 16)
    jz .re_exec_caps
    mov eax, [rsp + 52]
    add rax, r10
    mov dword [rsp + 128 + VAL_TYPE], JVT_INT
    mov [rsp + 128 + VAL_DATA], rax
    mov qword [rsp + 128 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_lastIndex]
    mov ecx, 9
    lea r8, [rsp + 128]
    call vm_hobj_set
.re_exec_caps:
    lea rdi, [rsp + 56]
    lea rsi, [rsp + 88]
    call regex_get_captures
    mov [rsp + 124], eax        ; grp_cnt
    mov rdi, rbx
    mov esi, eax
    call vm_harr_new
    test eax, eax
    js .done
    mov [rsp + 120], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax

    ; Push capture groups 0..grp_cnt-1
    xor r15d, r15d
.re_cap_l:
    cmp r15d, [rsp + 124]
    jae .re_set_props
    mov eax, [rsp + 56 + r15*4] ; start (relative to slice)
    mov ecx, [rsp + 88 + r15*4] ; end (relative to slice)
    lea rdi, [rsp + 128]
    call val_set_null
    test eax, eax
    js .re_cap_push
    cmp ecx, eax
    jb .re_cap_push
    sub ecx, eax                ; len
    mov rsi, [rsp + 24]
    add rsi, [rsp + 40]
    add rsi, rax
    mov edx, ecx
    push rcx
    mov rdi, rbx
    call vm_arena_strdup
    pop rcx
    mov dword [rsp + 128 + VAL_TYPE], JVT_STR
    mov [rsp + 128 + VAL_DATA], rax
    mov [rsp + 128 + VAL_LEN], rcx
.re_cap_push:
    mov rdi, rbx
    mov esi, [rsp + 120]
    lea rdx, [rsp + 128]
    call vm_harr_push
    inc r15d
    jmp .re_cap_l

.re_set_props:
    ; Set match.index and match.input on HARR_EXP_OBJ!
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r15d, eax               ; exp_id
    mov ecx, [rsp + 120]
    shl rcx, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov [r11 +  rcx + HARR_EXP_OBJ], r15d
    pop r11
    mov eax, [rsp + 48]
    add rax, [rsp + 40]
    mov dword [rsp + 128 + VAL_TYPE], JVT_INT
    mov [rsp + 128 + VAL_DATA], rax
    mov qword [rsp + 128 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_index]
    mov ecx, 5
    lea r8, [rsp + 128]
    call vm_hobj_set
    mov dword [rsp + 128 + VAL_TYPE], JVT_STR
    mov rax, [rsp + 24]
    mov [rsp + 128 + VAL_DATA], rax
    mov rax, [rsp + 32]
    mov [rsp + 128 + VAL_LEN], rax
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_input]
    mov ecx, 5
    lea r8, [rsp + 128]
    call vm_hobj_set
    jmp .done

.re_exec_reset_li:
    test r15d, (2 | 16)
    jz .done
    mov dword [rsp + 128 + VAL_TYPE], JVT_INT
    mov qword [rsp + 128 + VAL_DATA], 0
    mov qword [rsp + 128 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_lastIndex]
    mov ecx, 9
    lea r8, [rsp + 128]
    call vm_hobj_set
    jmp .done

.re_do_test:
    ; Get .source
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_source]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .ret_false

    lea rax, [rel s_empty_str]
    mov [rsp + 24], rax
    mov qword [rsp + 32], 0
    cmp qword [r12 + PF_ARGC], 1
    jb .re_test_li
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 24]
    lea rcx, [rsp + 32]
    call val_to_str
.re_test_li:
    mov qword [rsp + 40], 0
    mov r15, [r14 + HOBJ_EXTRA]
    test r15d, (2 | 16)
    jz .call_rt
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_lastIndex]
    mov ecx, 9
    lea r8, [rsp + 128]
    call vm_hobj_get
    test eax, eax
    jz .call_rt
    lea rdi, [rsp + 128]
    call val_to_int
    test rax, rax
    js .call_rt
    mov [rsp + 40], rax
    cmp rax, [rsp + 32]
    ja .rt_miss
.call_rt:
    mov r10, [rsp + 40]
    lea rax, [rsp + 52]
    push rax
    mov rdi, [rsp + 8 + VAL_DATA]
    mov esi, [rsp + 8 + VAL_LEN]
    mov rdx, r15
    mov rcx, [rsp + 8 + 24]
    add rcx, r10
    mov r8, [rsp + 8 + 32]
    sub r8, r10
    lea r9, [rsp + 8 + 48]
    call regex_find
    add rsp, 8
    test eax, eax
    jz .rt_miss
    test r15d, 16
    jz .rt_hit
    cmp dword [rsp + 48], 0
    jne .rt_miss
.rt_hit:
    test r15d, (2 | 16)
    jz .rt_true
    mov eax, [rsp + 52]
    add rax, [rsp + 40]
    mov dword [rsp + 128 + VAL_TYPE], JVT_INT
    mov [rsp + 128 + VAL_DATA], rax
    mov qword [rsp + 128 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_lastIndex]
    mov ecx, 9
    lea r8, [rsp + 128]
    call vm_hobj_set
.rt_true:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov qword [r13 + VAL_DATA], 1
    jmp .done
.rt_miss:
    test r15d, (2 | 16)
    jz .ret_false
    mov dword [rsp + 128 + VAL_TYPE], JVT_INT
    mov qword [rsp + 128 + VAL_DATA], 0
    mov qword [rsp + 128 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_lastIndex]
    mov ecx, 9
    lea r8, [rsp + 128]
    call vm_hobj_set
.ret_false:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov qword [r13 + VAL_DATA], 0
.done:
    add rsp, 160
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; vm_str_match(rdi=vm, rsi=pf, rdx=out_val)
vm_str_match:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=pat_val, [rsp+24..55]=starts[8], [rsp+56..87]=ends[8],
    ; [rsp+88]=flags, [rsp+96]=st_out, [rsp+100]=en_out, [rsp+104]=arr_id, [rsp+112]=off
    sub rsp, 128
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    cmp qword [r12 + PF_ARGC], 1
    jb .done

    ; Extract pattern & flags from RegExp HOBJ or string
    mov qword [rsp + 88], 0
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .pat_str
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rcx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_REGEXP
    jz .pat_str
    mov rdx, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
    mov [rsp + 88], rdx
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_source]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_get
    jmp .do_match
.pat_str:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + VAL_DATA]
    lea rcx, [rsp + VAL_LEN]
    call val_to_str

.do_match:
    test qword [rsp + 88], 2    ; global flag 'g'?
    jnz .global_match

    ; Single match with captures
    lea rax, [rsp + 100]
    push rax
    mov rdi, [rsp + 8 + VAL_DATA]
    mov esi, [rsp + 8 + VAL_LEN]
    mov rdx, [rsp + 8 + 88]
    mov rcx, [r12 + PF_OBJ + VAL_DATA]
    mov r8d, [r12 + PF_OBJ + VAL_LEN]
    lea r9, [rsp + 8 + 96]
    call regex_find
    add rsp, 8
    test eax, eax
    jz .done                    ; returns null on no match!

    lea rdi, [rsp + 24]
    lea rsi, [rsp + 56]
    call regex_get_captures
    mov r14d, eax               ; grp_cnt
    mov rdi, rbx
    mov esi, r14d
    call vm_harr_new
    test eax, eax
    js .done
    mov [rsp + 104], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax

    xor r15d, r15d
.cap_l:
    cmp r15d, r14d
    jae .done
    mov eax, [rsp + 24 + r15*4] ; start
    mov ecx, [rsp + 56 + r15*4] ; end
    sub rsp, 32
    mov rdi, rsp
    call val_set_null
    test eax, eax
    js .cap_push
    cmp ecx, eax
    jb .cap_push
    sub ecx, eax
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    add rsi, rax
    mov edx, ecx
    push rcx
    mov rdi, rbx
    call vm_arena_strdup
    pop rcx
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov [rsp + VAL_LEN], rcx
.cap_push:
    mov rdi, rbx
    mov esi, [rsp + 32 + 104]
    mov rdx, rsp
    call vm_harr_push
    add rsp, 32
    inc r15d
    jmp .cap_l

.global_match:
    mov dword [rsp + 104], -1   ; arr_id (allocated on first match)
    mov qword [rsp + 112], 0    ; off = 0
.gm_l:
    mov r14, [rsp + 112]
    cmp r14, [r12 + PF_OBJ + VAL_LEN]
    ja .gm_done
    lea rax, [rsp + 100]
    push rax
    mov rdi, [rsp + 8 + VAL_DATA]
    mov esi, [rsp + 8 + VAL_LEN]
    mov rdx, [rsp + 8 + 88]
    mov rcx, [r12 + PF_OBJ + VAL_DATA]
    add rcx, r14
    mov r8, [r12 + PF_OBJ + VAL_LEN]
    sub r8, r14
    lea r9, [rsp + 8 + 96]
    call regex_find
    add rsp, 8
    test eax, eax
    jz .gm_done
    cmp dword [rsp + 104], 0
    jge .gm_have_arr
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    mov [rsp + 104], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
.gm_have_arr:
    mov eax, [rsp + 96]
    mov ecx, [rsp + 100]
    mov edx, ecx
    sub edx, eax
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    add rsi, r14
    add rsi, rax
    push rcx
    push rdx
    mov rdi, rbx
    call vm_arena_strdup
    pop rdx
    pop rcx
    sub rsp, 32
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov [rsp + VAL_LEN], rdx
    mov rdi, rbx
    mov esi, [rsp + 32 + 104]
    mov rdx, rsp
    call vm_harr_push
    add rsp, 32
    ; Advance off
    mov eax, [rsp + 96]
    mov ecx, [rsp + 100]
    cmp ecx, eax
    ja .gm_adv
    inc ecx
.gm_adv:
    add [rsp + 112], rcx
    jmp .gm_l
.gm_done:

.done:
    add rsp, 128
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; vm_str_replace(rdi=vm, rsi=pf, rdx=out_val)
vm_str_replace:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..4095]=out_buf, [rsp+4096..4119]=pat_val, [rsp+4120]=repl_ptr, [rsp+4128]=repl_len, [rsp+4136]=flags
    sub rsp, 4160
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    ; Default: return original string
    mov rdi, r13
    lea rsi, [r12 + PF_OBJ]
    call val_copy
    cmp qword [r12 + PF_ARGC], 2
    jb .done

    ; Get replacement string (unless arg1 is a replacer callback function!)
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_FN
    je .chk_re_repl
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp + 4120]
    lea rcx, [rsp + 4128]
    call val_to_str
.chk_re_repl:

    ; Check if arg0 is RegExp HOBJ
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .plain_replace
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .plain_replace
    imul rcx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_REGEXP
    jz .plain_replace
    mov rdx, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
    mov [rsp + 4136], rdx
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_source]
    mov ecx, 6
    lea r8, [rsp + 4096]
    call vm_hobj_get

    ; If arg1 is a replacer callback function (str.replace(/re/g, fn)), invoke fn(match, g1.., offset, str)!
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_FN
    je .re_fn_repl
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_NATIVE_FN
    je .re_fn_repl

    ; Call regex_replace(pat, pat_len, flags, str, str_len, repl_ptr, [rsp+8]=repl_len, [rsp+16]=out_buf, [rsp+24]=4096)
    push 4096
    lea rax, [rsp + 8]          ; out_buf
    push rax
    push qword [rsp + 16 + 4128] ; repl_len
    mov rdi, [rsp + 24 + 4096 + VAL_DATA]
    mov esi, [rsp + 24 + 4096 + VAL_LEN]
    mov rdx, [rsp + 24 + 4136]
    mov rcx, [r12 + PF_OBJ + VAL_DATA]
    mov r8d, [r12 + PF_OBJ + VAL_LEN]
    mov r9, [rsp + 24 + 4120]
    call regex_replace
    add rsp, 24
    mov r14, rax                ; out_len
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r14
    call vm_arena_strdup
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r14
    jmp .done

.re_fn_repl:
    ; RegExp + callback replacer: str.replace(/re/g, (m, g1, ..., offset, str) => ...)
    ; Allocate output buffer in VM arena: cap = str_len * 2 + 4096
    mov rax, [r12 + PF_OBJ + VAL_LEN]
    shl rax, 1
    add rax, 4096
    mov r15, rax                ; out_cap
    mov rdi, rbx
    mov rsi, rax
    call vm_arena_alloc
    test rax, rax
    jz .done
    ; Local frame on stack:
    ; [rsp..239]=cb_args[10], [rsp+240..263]=cb_ret, [rsp+264..295]=starts[8], [rsp+296..327]=ends[8],
    ; [rsp+328]=out_ptr, [rsp+336]=out_cap, [rsp+344]=out_len, [rsp+352]=off, [rsp+360]=st_out(4)/en_out(4)
    ; [rsp+368]=repl_p, [rsp+376]=repl_l, [rsp+384]=grp_cnt
    sub rsp, 400
    mov [rsp + 328], rax
    mov [rsp + 336], r15
    mov qword [rsp + 344], 0
    mov qword [rsp + 352], 0
.rfr_loop:
    mov r14, [rsp + 352]        ; off
    mov rcx, [r12 + PF_OBJ + VAL_LEN]
    cmp r14, rcx
    ja .rfr_finish
    lea rax, [rsp + 364]        ; &en_out
    push rax
    mov rdi, [rsp + 8 + 400 + 4096 + VAL_DATA]
    mov esi, [rsp + 8 + 400 + 4096 + VAL_LEN]
    mov rdx, [rsp + 8 + 400 + 4136]
    mov rcx, [r12 + PF_OBJ + VAL_DATA]
    add rcx, r14
    mov r8, [r12 + PF_OBJ + VAL_LEN]
    sub r8, r14
    lea r9, [rsp + 8 + 360]     ; &st_out
    call regex_find
    add rsp, 8
    test eax, eax
    jz .rfr_tail

    ; Append unmatched prefix: str[off .. off + st_out]
    mov eax, [rsp + 360]        ; st_out (relative to off)
    test eax, eax
    jz .rfr_caps
    mov rdx, [rsp + 344]
    mov r8, [rsp + 336]
    sub r8, rdx
    dec r8
    cmp rax, r8
    jbe .rfr_pc
    mov rax, r8
.rfr_pc:
    test rax, rax
    jle .rfr_caps
    push rax
    mov rdi, [rsp + 8 + 328]
    add rdi, [rsp + 8 + 344]
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    add rsi, r14
    mov rdx, rax
    call mem_copy
    pop rax
    add [rsp + 344], rax

.rfr_caps:
    lea rdi, [rsp + 264]
    lea rsi, [rsp + 296]
    call regex_get_captures
    cmp eax, 8
    jbe .rfr_gc_ok
    mov eax, 8
.rfr_gc_ok:
    mov [rsp + 384], eax        ; grp_cnt
    xor ecx, ecx
.rfr_arg_l:
    cmp ecx, [rsp + 384]
    jae .rfr_arg_tail
    imul rdx, rcx, VAL_SIZE
    push rcx
    lea rdi, [rsp + 8 + rdx]
    call val_set_null
    pop rcx
    mov eax, [rsp + 264 + rcx*4] ; cap start (rel to off)
    mov r8d, [rsp + 296 + rcx*4] ; cap end
    test eax, eax
    js .rfr_arg_n
    cmp r8d, eax
    jb .rfr_arg_n
    sub r8d, eax
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    add rsi, r14
    add rsi, rax
    imul rdx, rcx, VAL_SIZE
    mov dword [rsp + rdx + VAL_TYPE], JVT_STR
    mov [rsp + rdx + VAL_DATA], rsi
    mov [rsp + rdx + VAL_LEN], r8
.rfr_arg_n:
    inc ecx
    jmp .rfr_arg_l
.rfr_arg_tail:
    ; Append offset (int) and orig_str (str)
    mov ecx, [rsp + 384]
    imul rdx, rcx, VAL_SIZE
    mov eax, [rsp + 360]
    add rax, r14
    mov dword [rsp + rdx + VAL_TYPE], JVT_INT
    mov [rsp + rdx + VAL_DATA], rax
    mov qword [rsp + rdx + VAL_LEN], 0
    add rdx, VAL_SIZE
    lea rdi, [rsp + rdx]
    lea rsi, [r12 + PF_OBJ]
    call val_copy
    ; Invoke callback
    mov r8d, [rsp + 384]
    add r8d, 2
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    xor edx, edx
    mov rcx, rsp
    lea r9, [rsp + 240]
    call js_call_val
    ; Convert cb_ret to string and append to out_buf
    mov rdi, rbx
    lea rsi, [rsp + 240]
    lea rdx, [rsp + 368]
    lea rcx, [rsp + 376]
    call val_to_str
    mov rax, [rsp + 376]
    mov rdx, [rsp + 344]
    mov r8, [rsp + 336]
    sub r8, rdx
    dec r8
    cmp rax, r8
    jbe .rfr_rc
    mov rax, r8
.rfr_rc:
    test rax, rax
    jle .rfr_adv
    push rax
    mov rdi, [rsp + 8 + 328]
    add rdi, [rsp + 8 + 344]
    mov rsi, [rsp + 8 + 368]
    mov rdx, rax
    call mem_copy
    pop rax
    add [rsp + 344], rax

.rfr_adv:
    mov eax, [rsp + 364]        ; en_out (rel to off)
    mov ecx, [rsp + 360]        ; st_out
    add [rsp + 352], rax
    ; If non-global, copy tail and finish
    test qword [rsp + 400 + 4136], 2
    jz .rfr_tail
    ; Prevent infinite loop on zero-length match
    cmp eax, ecx
    ja .rfr_loop
    mov r14, [rsp + 352]
    cmp r14, [r12 + PF_OBJ + VAL_LEN]
    jae .rfr_finish
    mov rdx, [rsp + 344]
    mov r8, [rsp + 336]
    dec r8
    cmp rdx, r8
    jae .rfr_z_inc
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    mov al, [rsi + r14]
    mov rdi, [rsp + 328]
    mov [rdi + rdx], al
    inc qword [rsp + 344]
.rfr_z_inc:
    inc qword [rsp + 352]
    jmp .rfr_loop

.rfr_tail:
    mov r14, [rsp + 352]
    mov rax, [r12 + PF_OBJ + VAL_LEN]
    sub rax, r14
    jle .rfr_finish
    mov rdx, [rsp + 344]
    mov r8, [rsp + 336]
    sub r8, rdx
    dec r8
    cmp rax, r8
    jbe .rfr_tc
    mov rax, r8
.rfr_tc:
    test rax, rax
    jle .rfr_finish
    push rax
    mov rdi, [rsp + 8 + 328]
    add rdi, [rsp + 8 + 344]
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    add rsi, r14
    mov rdx, rax
    call mem_copy
    pop rax
    add [rsp + 344], rax

.rfr_finish:
    mov rdi, [rsp + 328]
    mov rcx, [rsp + 344]
    mov byte [rdi + rcx], 0
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rdi
    mov [r13 + VAL_LEN], rcx
    add rsp, 400
    jmp .done

.plain_replace:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 4096]       ; needle_ptr
    lea rcx, [rsp + 4104]       ; needle_len
    call val_to_str
    mov rdi, [r12 + PF_OBJ + VAL_DATA]
    mov rsi, [r12 + PF_OBJ + VAL_LEN]
    mov rdx, [rsp + 4096]
    mov rcx, [rsp + 4104]
    call str_find_substr
    test rax, rax
    js .done
    mov r14, rax                ; match pos
    ; If arg1 is a replacer callback function, invoke cb(match, offset, orig_str) with this=0!
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_FN
    jne .pr_have_repl
    sub rsp, 128
    mov dword [rsp + 0 + VAL_TYPE], JVT_STR
    mov rax, [rsp + 128 + 4096]
    mov [rsp + 0 + VAL_DATA], rax
    mov rax, [rsp + 128 + 4104]
    mov [rsp + 0 + VAL_LEN], rax
    mov dword [rsp + 24 + VAL_TYPE], JVT_INT
    mov [rsp + 24 + VAL_DATA], r14
    mov qword [rsp + 24 + VAL_LEN], 0
    lea rdi, [rsp + 48]
    lea rsi, [r12 + PF_OBJ]
    call val_copy
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    xor edx, edx
    mov rcx, rsp
    mov r8d, 3
    lea r9, [rsp + 72]
    call js_call_val
    mov rdi, rbx
    lea rsi, [rsp + 72]
    lea rdx, [rsp + 128 + 4120]
    lea rcx, [rsp + 128 + 4128]
    call val_to_str
    add rsp, 128
    cmp dword [rbx + VM_ERROR], 0
    jne .done
.pr_have_repl:
    xor r15, r15                ; out_pos
    ; Copy prefix [0..r14)
    cmp r14, 4090
    ja .done
    mov rdi, rsp
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    mov rdx, r14
    call mem_copy
    add r15, r14
    ; Copy repl
    mov rdx, [rsp + 4128]
    mov rcx, 4090
    sub rcx, r15
    cmp rdx, rcx
    cmova rdx, rcx
    lea rdi, [rsp + r15]
    mov rsi, [rsp + 4120]
    push rdx
    call mem_copy
    pop rdx
    add r15, rdx
    ; Copy tail [r14 + needle_len .. str_len)
    mov rax, r14
    add rax, [rsp + 4104]
    mov rdx, [r12 + PF_OBJ + VAL_LEN]
    cmp rax, rdx
    jae .pr_fin
    sub rdx, rax
    mov rcx, 4090
    sub rcx, r15
    cmp rdx, rcx
    cmova rdx, rcx
    lea rdi, [rsp + r15]
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    add rsi, rax
    push rdx
    call mem_copy
    pop rdx
    add r15, rdx
.pr_fin:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r15
    call vm_arena_strdup
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r15

.done:
    add rsp, 4160
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; URL, URLSearchParams & FormData
; ============================================================================

; vm_urlsp_parse_into(rdi=vm, esi=keys_arr, edx=vals_arr, rcx=str_ptr, r8=str_len)
vm_urlsp_parse_into:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                 ; [rsp..23]=kv_tmp, [rsp+24]=keys_arr, [rsp+28]=vals_arr
    mov rbx, rdi
    mov [rsp + 24], esi
    mov [rsp + 28], edx
    mov r12, rcx
    mov r13, r8
    test r13, r13
    jz .done
    cmp byte [r12], '?'
    jne .loop
    inc r12
    dec r13

.loop:
    test r13, r13
    jz .done
    ; Find '&' or end
    xor r14, r14
.find_amp:
    cmp r14, r13
    jae .got_pair
    cmp byte [r12 + r14], '&'
    je .got_pair
    inc r14
    jmp .find_amp
.got_pair:
    test r14, r14
    jz .next_pair
    ; Find '=' inside [r12 .. r12+r14)
    xor r15, r15
.find_eq:
    cmp r15, r14
    jae .no_eq
    cmp byte [r12 + r15], '='
    je .has_eq
    inc r15
    jmp .find_eq
.has_eq:
    ; key = [r12, r15], val = [r12+r15+1, r14-r15-1]
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r15
    call vm_arena_strdup
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov [rsp + VAL_LEN], r15
    mov rdi, rbx
    mov esi, [rsp + 24]
    mov rdx, rsp
    call vm_harr_push

    lea rsi, [r12 + r15 + 1]
    mov rdx, r14
    sub rdx, r15
    dec rdx
    push rdx
    mov rdi, rbx
    call vm_arena_strdup
    pop rdx
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov [rsp + VAL_LEN], rdx
    mov rdi, rbx
    mov esi, [rsp + 28]
    mov rdx, rsp
    call vm_harr_push
    jmp .next_pair

.no_eq:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r14
    call vm_arena_strdup
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov [rsp + VAL_LEN], r14
    mov rdi, rbx
    mov esi, [rsp + 24]
    mov rdx, rsp
    call vm_harr_push
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel s_empty_str]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 28]
    mov rdx, rsp
    call vm_harr_push

.next_pair:
    add r12, r14
    sub r13, r14
    test r13, r13
    jz .done
    inc r12                     ; skip '&'
    dec r13
    jmp .loop

.done:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_exec_urlsp_ctor(rdi=vm, rsi=pf, rdx=out_val)
vm_exec_urlsp_ctor:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    mov r15d, eax
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    mov [rsp + 16], eax
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_URLSP
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r15
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], rax
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    mov qword [r13 + VAL_LEN], 0

    cmp qword [r12 + PF_ARGC], 1
    jb .done
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, rbx
    mov esi, r15d
    mov edx, [rsp + 16]
    mov rcx, [rsp]
    mov r8, [rsp + 8]
    call vm_urlsp_parse_into

.done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_exec_url_ctor(rdi=vm, rsi=pf, rdx=out_val)
; Parses scheme://hostname[:port]/pathname?search into HOBJ properties + searchParams!
vm_exec_url_ctor:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=val_tmp, [rsp+24]=url_ptr, [rsp+32]=url_len, [rsp+40]=obj_id, [rsp+48]=sp_ptr, [rsp+56]=sp_len
    sub rsp, 64
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov [rsp + 40], eax
    imul rcx, rax, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_URL
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0

    lea rax, [rel s_empty_str]
    mov [rsp + 24], rax
    mov qword [rsp + 32], 0
    mov [rsp + 48], rax
    mov qword [rsp + 56], 0
    cmp qword [r12 + PF_ARGC], 1
    jb .mk_sp
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 24]
    lea rcx, [rsp + 32]
    call val_to_str

    ; Set .href
    mov rdi, rbx
    mov rsi, [rsp + 24]
    mov rdx, [rsp + 32]
    call vm_arena_strdup
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov rcx, [rsp + 32]
    mov [rsp + VAL_LEN], rcx
    mov rdi, rbx
    mov esi, [rsp + 40]
    lea rdx, [rel s_href]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set

    ; Parse protocol (up to ':' inclusive)
    mov r14, [rsp + 24]         ; cur
    mov r15, [rsp + 32]         ; rem
    xor rcx, rcx
.find_col:
    cmp rcx, r15
    jae .no_proto
    cmp byte [r14 + rcx], ':'
    je .got_proto
    inc rcx
    jmp .find_col
.got_proto:
    inc rcx                     ; include ':'
    push rcx
    mov rdi, rbx
    mov rsi, r14
    mov rdx, rcx
    call vm_arena_strdup
    pop rcx
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov [rsp + VAL_LEN], rcx
    push rcx
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel s_protocol]
    mov ecx, 8
    lea r8, [rsp + 8]
    call vm_hobj_set
    pop rcx
    add r14, rcx
    sub r15, rcx
    ; Skip '//'
    cmp r15, 2
    jb .no_proto
    cmp byte [r14], '/'
    jne .no_proto
    cmp byte [r14 + 1], '/'
    jne .no_proto
    add r14, 2
    sub r15, 2
.no_proto:
    ; Parse hostname (up to ':', '/', '?', '#', or end)
    xor rcx, rcx
.find_host:
    cmp rcx, r15
    jae .got_host
    mov al, [r14 + rcx]
    cmp al, ':'
    je .got_host
    cmp al, '/'
    je .got_host
    cmp al, '?'
    je .got_host
    cmp al, '#'
    je .got_host
    inc rcx
    jmp .find_host
.got_host:
    push rcx
    mov rdi, rbx
    mov rsi, r14
    mov rdx, rcx
    call vm_arena_strdup
    pop rcx
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov [rsp + VAL_LEN], rcx
    push rcx
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel s_hostname]
    mov ecx, 8
    lea r8, [rsp + 8]
    call vm_hobj_set
    pop rcx
    add r14, rcx
    sub r15, rcx
    ; Skip optional :port
    test r15, r15
    jz .set_def_path
    cmp byte [r14], ':'
    jne .parse_path
.skip_port:
    test r15, r15
    jz .set_def_path
    mov al, [r14]
    cmp al, '/'
    je .parse_path
    cmp al, '?'
    je .parse_path
    cmp al, '#'
    je .parse_path
    inc r14
    dec r15
    jmp .skip_port

.parse_path:
    xor rcx, rcx
.find_path:
    cmp rcx, r15
    jae .got_path
    mov al, [r14 + rcx]
    cmp al, '?'
    je .got_path
    cmp al, '#'
    je .got_path
    inc rcx
    jmp .find_path
.got_path:
    test rcx, rcx
    jz .set_def_path
    push rcx
    mov rdi, rbx
    mov rsi, r14
    mov rdx, rcx
    call vm_arena_strdup
    pop rcx
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov [rsp + VAL_LEN], rcx
    push rcx
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel s_pathname]
    mov ecx, 8
    lea r8, [rsp + 8]
    call vm_hobj_set
    pop rcx
    add r14, rcx
    sub r15, rcx
    jmp .parse_search

.set_def_path:
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel s_slash_root]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 1
    mov rdi, rbx
    mov esi, [rsp + 40]
    lea rdx, [rel s_pathname]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_set

.parse_search:
    test r15, r15
    jz .set_empty_search
    cmp byte [r14], '?'
    jne .set_empty_search
    xor rcx, rcx
.find_q:
    cmp rcx, r15
    jae .got_q
    cmp byte [r14 + rcx], '#'
    je .got_q
    inc rcx
    jmp .find_q
.got_q:
    mov [rsp + 48], r14
    mov [rsp + 56], rcx
    push rcx
    mov rdi, rbx
    mov rsi, r14
    mov rdx, rcx
    call vm_arena_strdup
    pop rcx
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov [rsp + VAL_LEN], rcx
    mov rdi, rbx
    mov esi, [rsp + 40]
    lea rdx, [rel s_search]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set
    jmp .mk_sp

.set_empty_search:
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel s_empty_str]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 40]
    lea rdx, [rel s_search]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set

.mk_sp:
    ; Create searchParams HOBJ (OBJF_URLSP)
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    mov r15d, eax
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    push rax
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_URLSP
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r15
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], rax
    pop rdx
    mov rdi, rbx
    mov esi, r15d
    mov rcx, [rsp + 48]
    mov r8, [rsp + 56]
    call vm_urlsp_parse_into

    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r14
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 40]
    lea rdx, [rel s_searchParams]
    mov ecx, 12
    mov r8, rsp
    call vm_hobj_set

.done:
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; vm_exec_urlsp_method(rdi=vm, rsi=pf, rdx=out_val, rcx=hobj_ptr)
; Supports: get, set, append, has, delete, toString
vm_exec_urlsp_method:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 1088               ; [rsp..1023]=str_buf, [rsp+1024..]=kv locals
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14d, [rcx + HOBJ_EXTRA]   ; keys arr
    mov r15d, [rcx + HOBJ_EXTRA2]  ; vals arr

    ; .toString()
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_toString]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .usp_append
    xor r8, r8                  ; out_pos
    mov rax, r14
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r9, [r11 +  rax]
    pop r11
    mov rax, r15
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r10, [r11 +  rax]
    pop r11
    xor r11d, r11d
.ts_l:
    cmp r11d, [r9 + HARR_LEN]
    jae .ts_fin
    test r11d, r11d
    jz .ts_k
    cmp r8, 1020
    jae .ts_fin
    mov byte [rsp + r8], '&'
    inc r8
.ts_k:
    imul rax, r11, VAL_SIZE
    mov rsi, [r9 + HARR_DATA]
    mov rdx, [rsi + rax + VAL_LEN]
    mov rsi, [rsi + rax + VAL_DATA]
    mov rcx, 1018
    sub rcx, r8
    cmp rdx, rcx
    cmova rdx, rcx
    push r8
    push r9
    push r10
    push r11
    push rdx
    lea rdi, [rsp + 40 + r8]
    call mem_copy
    pop rdx
    pop r11
    pop r10
    pop r9
    pop r8
    add r8, rdx
    mov byte [rsp + r8], '='
    inc r8
    imul rax, r11, VAL_SIZE
    mov rsi, [r10 + HARR_DATA]
    mov rdx, [rsi + rax + VAL_LEN]
    mov rsi, [rsi + rax + VAL_DATA]
    mov rcx, 1020
    sub rcx, r8
    cmp rdx, rcx
    cmova rdx, rcx
    push r8
    push r9
    push r10
    push r11
    push rdx
    lea rdi, [rsp + 40 + r8]
    call mem_copy
    pop rdx
    pop r11
    pop r10
    pop r9
    pop r8
    add r8, rdx
    inc r11d
    jmp .ts_l
.ts_fin:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r8
    push r8
    call vm_arena_strdup
    pop r8
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r8
    jmp .done

.usp_append:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_append]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .usp_map
    cmp qword [r12 + PF_ARGC], 2
    jb .done
    ; Convert both args to string and push
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 1024]
    lea rcx, [rsp + 1032]
    call val_to_str
    mov rdi, rbx
    mov rsi, [rsp + 1024]
    mov rdx, [rsp + 1032]
    call vm_arena_strdup
    mov dword [rsp + 1040 + VAL_TYPE], JVT_STR
    mov [rsp + 1040 + VAL_DATA], rax
    mov rax, [rsp + 1032]
    mov [rsp + 1040 + VAL_LEN], rax
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rsp + 1040]
    call vm_harr_push

    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp + 1024]
    lea rcx, [rsp + 1032]
    call val_to_str
    mov rdi, rbx
    mov rsi, [rsp + 1024]
    mov rdx, [rsp + 1032]
    call vm_arena_strdup
    mov dword [rsp + 1040 + VAL_TYPE], JVT_STR
    mov [rsp + 1040 + VAL_DATA], rax
    mov rax, [rsp + 1032]
    mov [rsp + 1040 + VAL_LEN], rax
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rsp + 1040]
    call vm_harr_push
    jmp .done

.usp_map:
    ; Delegate .get / .set / .has / .delete directly to vm_exec_map_method!
    mov eax, [r12 + PF_OBJ + VAL_DATA]
    imul rax, HOBJ_SIZE
    lea rcx, [rbx + VM_OBJS_OFF + rax]
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call vm_exec_map_method

.done:
    add rsp, 1088
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; vm_exec_formdata_method(rdi=vm, rsi=pf, rdx=out_val, rcx=hobj_ptr)
; Reuses URLSearchParams/Map logic: .append, .set, .get, .has, .delete
vm_exec_formdata_method:
    jmp vm_exec_urlsp_method

; ============================================================================
; MutationObserver & ShadowDOM
; ============================================================================

; vm_exec_mutobs_method(rdi=vm, rsi=pf, rdx=out_val, rcx=hobj_ptr)
vm_exec_mutobs_method:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx

    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_observe]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .mo_disc
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NODE
    jne .done
    ; Claim an observer slot in VM_OBS_OFF
    xor ecx, ecx
.find_slot:
    cmp ecx, VM_OBS_CAP
    jae .done
    mov rax, rcx
    shl rax, 4
    cmp dword [rbx + VM_OBS_OFF + rax + OBS_ACTIVE], 0
    je .claim
    inc ecx
    jmp .find_slot
.claim:
    mov dword [rbx + VM_OBS_OFF + rax + OBS_ACTIVE], 1
    mov edx, [r12 + PF_ARGS + VAL_DATA]
    mov [rbx + VM_OBS_OFF + rax + OBS_TARGET], edx
    mov edx, [r14 + HOBJ_EXTRA]
    mov [rbx + VM_OBS_OFF + rax + OBS_CB_FN], edx
    mov edx, [r12 + PF_OBJ + VAL_DATA]
    mov [rbx + VM_OBS_OFF + rax + OBS_OBJ_ID], edx
    mov [r14 + HOBJ_EXTRA2], rcx
    jmp .done

.mo_disc:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_disconnect]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .mo_tr
    mov edx, [r12 + PF_OBJ + VAL_DATA]
    xor ecx, ecx
.disc_l:
    cmp ecx, VM_OBS_CAP
    jae .done
    mov rax, rcx
    shl rax, 4
    cmp [rbx + VM_OBS_OFF + rax + OBS_OBJ_ID], edx
    jne .disc_n
    mov dword [rbx + VM_OBS_OFF + rax + OBS_ACTIVE], 0
.disc_n:
    inc ecx
    jmp .disc_l

.mo_tr:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_takeRecords]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .done
    mov rdi, rbx
    mov esi, 4
    call vm_harr_new
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax

.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_notify_mutation(rdi=vm, esi=node_idx, rdx=type_str, ecx=type_len)
vm_notify_mutation:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                 ; [rsp..23]=rec_val, [rsp+24..47]=arr_val
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov r14d, ecx

    xor r15d, r15d
.loop:
    cmp r15d, VM_OBS_CAP
    jae .done
    mov rax, r15
    shl rax, 4
    cmp dword [rbx + VM_OBS_OFF + rax + OBS_ACTIVE], 0
    je .next
    mov ecx, [rbx + VM_OBS_OFF + rax + OBS_TARGET]
    cmp ecx, r12d
    je .fire
    ; Also fire if target is immediate parent of mutated node
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd r10, r12d
    shl r10, 7
    cmp [r9 + r10 + NODE_PARENT], ecx
    jne .next
.fire:
    ; Build MutationRecord { type: type_str, target: node } inside 1-element array
    push rax
    mov rdi, rbx
    call vm_hobj_new
    pop rdx
    test eax, eax
    js .next
    push rdx
    push rax
    mov dword [rsp + 16 + VAL_TYPE], JVT_STR
    mov [rsp + 16 + VAL_DATA], r13
    mov [rsp + 16 + VAL_LEN], r14
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_type]
    mov ecx, 4
    lea r8, [rsp + 16]
    call vm_hobj_set
    mov eax, [rsp]
    mov dword [rsp + 16 + VAL_TYPE], JVT_NODE
    mov [rsp + 16 + VAL_DATA], r12
    mov qword [rsp + 16 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_target]
    mov ecx, 6
    lea r8, [rsp + 16]
    call vm_hobj_set

    mov rdi, rbx
    mov esi, 4
    call vm_harr_new
    pop rcx                     ; rec obj_id
    pop rdx                     ; obs offset
    test eax, eax
    js .next
    push rdx
    push rax
    mov dword [rsp + 16 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 16 + VAL_DATA], rcx
    mov qword [rsp + 16 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rsp + 16]
    call vm_harr_push
    pop rax                     ; arr_id
    pop rdx                     ; obs offset
    mov dword [rsp + 24 + VAL_TYPE], JVT_ARR
    mov [rsp + 24 + VAL_DATA], rax
    mov qword [rsp + 24 + VAL_LEN], 0
    mov esi, [rbx + VM_OBS_OFF + rdx + OBS_CB_FN]
    test esi, esi
    js .next
    mov rdi, rbx
    mov edx, -1
    lea rcx, [rsp + 24]
    xor r8d, r8d
    call vm_enqueue_mt
.next:
    inc r15d
    jmp .loop

.done:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_attach_shadow(rdi=vm, esi=host_node_idx, rdx=out_val, rcx=pf)
vm_attach_shadow:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 40                 ; [rsp..23]=tmp_val, [rsp+24]=p, [rsp+32]=l
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov r14, rcx

    ; Return existing shadowRoot if already attached
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    call dom_get_shadow_root
    test eax, eax
    jns .ret_sr

    ; Parse optional { mode: "closed" | "open" }
    xor edx, edx                ; mode = 0 ("open")
    test r14, r14
    jz .do_attach
    cmp qword [r14 + PF_ARGC], 1
    jb .do_attach
    cmp dword [r14 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .do_attach
    mov rdi, rbx
    mov esi, [r14 + PF_ARGS + VAL_DATA]
    lea rdx, [rel s_mode]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_get
    xor edx, edx
    test eax, eax
    jz .do_attach
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 24]
    lea rcx, [rsp + 32]
    call val_to_str
    mov rdi, [rsp + 24]
    mov rsi, [rsp + 32]
    lea rdx, [rel s_closed]
    mov ecx, 6
    call str_eq
    mov edx, eax                ; 1 if "closed", 0 otherwise

.do_attach:
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    call dom_attach_shadow
    test eax, eax
    js .done
.ret_sr:
    mov dword [r13 + VAL_TYPE], JVT_NODE
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
.done:
    add rsp, 40
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_get_shadow_root(rdi=vm, esi=host_node_idx) -> eax = shadow_node_idx or -1 (null if closed)
vm_get_shadow_root:
    mov r8, [rdi + VM_DOC]
    mov rdi, r8
    push r8
    call dom_get_shadow_root
    pop r8
    test eax, eax
    js .miss
    ; Per Shadow DOM v1 spec, element.shadowRoot returns null for closed shadow roots (flag 0x100)
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, eax
    shl rcx, 7
    test dword [r9 + rcx + NODE_FLAGS], 0x100
    jnz .miss
    ret
.miss:
    mov eax, -1
    ret

; ============================================================================
; SPA Array & Object Helpers: .map/.filter/.forEach, Object.*, Array.isArray
; ============================================================================

; vm_arr_hof(rdi=vm, rsi=pf, rdx=out_val, ecx=mode: 0=map, 1=filter, 2=forEach)
vm_arr_hof:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..71]=cb_args[3], [rsp+72..95]=cb_ret, [rsp+96]=res_arr_id, [rsp+100]=mode,
    ; [rsp+104]=src_id, [rsp+108]=src_kind (0=ARR, 1=HOBJ), [rsp+112]=alen, [rsp+120..143]=idx_buf
    sub rsp, 160
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov [rsp + 100], ecx

    ; Null/undefined receiver -> throw TypeError per ES spec!
    cmp dword [r12 + PF_OBJ + VAL_TYPE], JVT_NULL
    jne .not_null_recv
    mov rdi, rbx
    mov esi, OBJ_TYPEERROR_CTOR
    lea rdx, [rel s_err_null_obj_vm]
    mov ecx, 42
    call es_throw_err
    jmp .done
.not_null_recv:
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_FN
    jne .done
    mov r14d, [r12 + PF_ARGS + VAL_DATA] ; cb fn_idx

    ; Determine source kind: JVT_ARR vs array-like JVT_HOBJ / Math / JSON
    mov eax, [r12 + PF_OBJ + VAL_TYPE]
    cmp eax, JVT_ARR
    je .src_arr
    cmp eax, JVT_HOBJ
    je .src_hobj
    cmp eax, JVT_OBJ
    jne .done
    mov rax, [r12 + PF_OBJ + VAL_DATA]
    cmp rax, OBJ_MATH
    je .src_math
    cmp rax, OBJ_JSON
    je .src_json
    jmp .done
.src_math:
    mov eax, [rel g_math_hobj]
    jmp .src_hobj_id
.src_json:
    mov eax, [rel g_json_hobj]
    jmp .src_hobj_id
.src_hobj:
    mov eax, [r12 + PF_OBJ + VAL_DATA]
.src_hobj_id:
    mov [rsp + 104], eax
    mov dword [rsp + 108], 1
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_length]
    mov ecx, 6
    lea r8, [rsp + 72]
    call vm_hobj_get
    xor eax, eax
    test eax, eax
    ; Read length from [rsp + 72]
    lea rdi, [rsp + 72]
    call val_to_int
    test rax, rax
    jns .len_pos
    xor eax, eax
.len_pos:
    mov [rsp + 112], eax
    jmp .alloc_res
.src_arr:
    mov eax, [r12 + PF_OBJ + VAL_DATA]
    mov [rsp + 104], eax
    mov dword [rsp + 108], 0
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov eax, [r11 +  rax + HARR_LEN]
    pop r11
    mov [rsp + 112], eax

.alloc_res:
    mov dword [rsp + 96], -1
    cmp dword [rsp + 100], 2
    je .loop_init
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    mov [rsp + 96], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax

.loop_init:
    xor r15d, r15d
.loop:
    cmp r15d, [rsp + 112]
    jae .done
    cmp dword [rsp + 108], 0
    jne .get_hobj_elem
    mov eax, [rsp + 104]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .done
    mov rdi, rbx
    mov esi, eax
    mov edx, r15d
    mov rcx, rsp
    call vm_harr_get
    jmp .prep_cb
.get_hobj_elem:
    mov rdi, r15
    lea rsi, [rsp + 120]
    call i64_to_dec
    mov rdi, rbx
    mov esi, [rsp + 104]
    lea rdx, [rsp + 120]
    mov rcx, rax
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .next                    ; skip missing properties in array-likes!
.prep_cb:
    ; cb_args[1] = i, cb_args[2] = PF_OBJ
    mov dword [rsp + VAL_SIZE + VAL_TYPE], JVT_INT
    mov [rsp + VAL_SIZE + VAL_DATA], r15
    mov qword [rsp + VAL_SIZE + VAL_LEN], 0
    lea rdi, [rsp + VAL_SIZE*2]
    lea rsi, [r12 + PF_OBJ]
    call val_copy

    ; Pass optional thisArg (arg1) per ES5 Array.prototype.{map,filter,forEach} spec!
    xor edx, edx
    cmp qword [r12 + PF_ARGC], 2
    jb .hof_call
    lea rdx, [r12 + PF_ARGS + VAL_SIZE]
.hof_call:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    mov rcx, rsp
    mov r8d, 3
    lea r9, [rsp + 72]
    call js_call_val
    cmp dword [rbx + VM_ERROR], 0
    jne .done

    mov eax, [rsp + 100]
    test eax, eax
    jz .do_map
    cmp eax, 1
    jne .next
    ; filter: push original elem if truthy
    lea rdi, [rsp + 72]
    call val_is_truthy
    test eax, eax
    jz .next
    mov rdi, rbx
    mov esi, [rsp + 96]
    mov rdx, rsp
    call vm_harr_push
    jmp .next
.do_map:
    mov rdi, rbx
    mov esi, [rsp + 96]
    lea rdx, [rsp + 72]
    call vm_harr_push
.next:
    inc r15d
    jmp .loop

.done:
    add rsp, 160
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; vm_exec_object_ns(rdi=vm, rsi=pf, rdx=out_val)
; Supports Object.keys(obj), Object.assign(dst, src), Object.create(proto)
vm_exec_object_ns:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    ; Object.keys(obj)
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_keys]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .obj_assign
    cmp qword [r12 + PF_ARGC], 1
    jb .ok_throw_null
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NULL
    je .ok_throw_null
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    mov r14d, eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .done
    jmp .ok_hobj_go
.ok_throw_null:
    mov rdi, rbx
    mov esi, OBJ_TYPEERROR_CTOR
    lea rdx, [rel s_err_null_obj_vm]
    mov ecx, 42
    call es_throw_err
    jmp .done
.ok_hobj_go:
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rax, HOBJ_SIZE
    lea r15, [rbx + VM_OBJS_OFF + rax]
    xor ecx, ecx
.ok_l:
    cmp ecx, [r15 + HOBJ_PROP_COUNT]
    jae .done
    imul rax, rcx, PROP_SIZE
    ; Skip internal VM-only metadata keys (never hide user `__*` properties!)
    mov r10, [r15 + HOBJ_PROPS_PTR]
    mov r8, [r10 + rax + PROP_KEY_PTR]
    mov r9, [r10 + rax + PROP_KEY_LEN]
    mov rdi, r8
    mov rsi, r9
    call vm_is_internal_key
    test eax, eax
    jnz .ok_n
.ok_push:
    push rcx
    mov dword [rsp + 8 + VAL_TYPE], JVT_STR
    mov [rsp + 8 + VAL_DATA], r8
    mov [rsp + 8 + VAL_LEN], r9
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rsp + 8]
    call vm_harr_push
    pop rcx
.ok_n:
    inc ecx
    jmp .ok_l

.obj_assign:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_assign]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .obj_create
    cmp qword [r12 + PF_ARGC], 1
    jb .ok_throw_null
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NULL
    je .ok_throw_null
    mov rdi, r13
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    je .oa_have_dst
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    je .oa_arr_dst
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NODE
    je .oa_node_dst
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_FN
    je .oa_fn_dst
    ; Box primitive target into HOBJ (ES Object.assign ToObject(target)!)
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_prim_key_vm]
    mov ecx, 8
    lea r8, [r12 + PF_ARGS]
    call vm_hobj_set
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_PROTO_OBJ]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .oa_start_srcs
.oa_have_dst:
    mov r14d, [r12 + PF_ARGS + VAL_DATA]
    jmp .oa_start_srcs
.oa_arr_dst:
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .done
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea rcx, [r11 +  rax]
    pop r11
    mov r14d, [rcx + HARR_EXP_OBJ]
    test r14d, r14d
    jns .oa_start_srcs
    push rcx
    mov rdi, rbx
    call vm_hobj_new
    pop rcx
    test eax, eax
    js .done
    mov [rcx + HARR_EXP_OBJ], eax
    mov r14d, eax
    jmp .oa_start_srcs
.oa_node_dst:
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    call vm_get_node_expando
    test eax, eax
    js .done
    mov r14d, eax
    jmp .oa_start_srcs
.oa_fn_dst:
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    call vm_get_fn_obj
    test eax, eax
    js .done
    mov r14d, eax
.oa_start_srcs:
    mov r15d, 1
.oa_arg:
    cmp r15, [r12 + PF_ARGC]
    jae .done
    imul rax, r15, VAL_SIZE
    cmp dword [r12 + PF_ARGS + rax + VAL_TYPE], JVT_STR
    je .oa_str_src
    cmp dword [r12 + PF_ARGS + rax + VAL_TYPE], JVT_HOBJ
    jne .oa_na
    mov eax, [r12 + PF_ARGS + rax + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .oa_na
    imul rax, HOBJ_SIZE
    lea r8, [rbx + VM_OBJS_OFF + rax]
    xor ecx, ecx
.oa_p:
    cmp ecx, [r8 + HOBJ_PROP_COUNT]
    jae .oa_na
    imul rdx, rcx, PROP_SIZE
    push rcx
    push r8
    mov r10, [r8 + HOBJ_PROPS_PTR]
    mov rdi, rbx
    mov esi, r14d
    mov r9, rdx
    mov rdx, [r10 + r9 + PROP_KEY_PTR]
    mov rcx, [r10 + r9 + PROP_KEY_LEN]
    lea r8, [r10 + r9 + PROP_VAL]
    call vm_hobj_set
    pop r8
    pop rcx
    inc ecx
    jmp .oa_p
.oa_str_src:
    ; Copy own enumerable indices "0".."len-1" from string source!
    mov r8, [r12 + PF_ARGS + rax + VAL_DATA]
    mov r9, [r12 + PF_ARGS + rax + VAL_LEN]
    xor ecx, ecx
.oa_sl:
    cmp rcx, r9
    jae .oa_na
    push rcx
    push r8
    push r9
    sub rsp, 48
    mov rdi, rcx
    lea rsi, [rsp + 24]
    call i64_to_dec
    push rax
    mov rdi, rbx
    mov rsi, [rsp + 8 + 48 + 8] ; r8
    add rsi, [rsp + 8 + 48 + 16] ; rcx
    mov edx, 1
    call vm_arena_strdup
    mov dword [rsp + 8 + VAL_TYPE], JVT_STR
    mov [rsp + 8 + VAL_DATA], rax
    mov qword [rsp + 8 + VAL_LEN], 1
    pop rcx                     ; key_len
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rsp + 24]
    mov r8, rsp
    call vm_hobj_set
    add rsp, 48
    pop r9
    pop r8
    pop rcx
    inc rcx
    jmp .oa_sl
.oa_na:
    inc r15d
    jmp .oa_arg

.obj_create:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_create]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .done
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .done
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    lea r8, [r12 + PF_ARGS]
    call vm_hobj_set

.done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vm_exec_array_ns(rdi=vm, rsi=pf, rdx=out_val)
; Supports Array.isArray(v)
vm_exec_array_ns:
    push r12
    push r13
    mov r12, rsi
    mov r13, rdx
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_isArray]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .done
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .ret_b
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    sete al
.ret_b:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
.done:
    pop r13
    pop r12
    ret

; vm_to_primitive_in_place(rdi=vm, rsi=val_ptr)
; Converts JVT_HOBJ in-place via __prim__ / valueOf() / toString() (Date prefers toString!).
vm_to_primitive_in_place:
    push rbx
    push r12
    sub rsp, 72                 ; [rsp..23]=fn, [rsp+24..47]=res
    mov rbx, rdi
    mov r12, rsi
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .ret
    ; 1. Unwrap boxed __prim__
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_prim_key_vm]
    mov ecx, 8
    lea r8, [rsp + 24]
    call vm_hobj_get_raw
    test eax, eax
    jz .chk_date
    mov rdi, r12
    lea rsi, [rsp + 24]
    call val_copy
    jmp .ret
.chk_date:
    mov eax, [r12 + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], 0x80000000 ; OBJF_DATE
    jnz .try_ts
    ; 2. Try .valueOf()
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_valueOf_vm]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .try_ts
    cmp dword [rsp + VAL_TYPE], JVT_FN
    je .tp_vo_call
    cmp dword [rsp + VAL_TYPE], JVT_NATIVE_FN
    jne .try_ts
.tp_vo_call:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 24]
    call js_call_val
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    je .try_ts
    mov rdi, r12
    lea rsi, [rsp + 24]
    call val_copy
    jmp .ret
.try_ts:
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel s_toString]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .try_date_str
    cmp dword [rsp + VAL_TYPE], JVT_FN
    je .tp_ts_call
    cmp dword [rsp + VAL_TYPE], JVT_NATIVE_FN
    jne .try_date_str
.tp_ts_call:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r12
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 24]
    call js_call_val
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    je .tp_throw
    mov rdi, r12
    lea rsi, [rsp + 24]
    call val_copy
    jmp .ret
.tp_throw:
    mov rdi, rbx
    mov esi, OBJ_TYPEERROR_CTOR
    lea rdx, [rel s_err_null_obj_vm]
    mov ecx, 42
    call es_throw_err
    jmp .ret
.try_date_str:
    mov eax, [r12 + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], 0x80000000
    jz .ret
    ; Date default ToPrimitive string matches Date.prototype.toString() ("2026-01-01T00:00:00.000Z")
    mov dword [r12 + VAL_TYPE], JVT_STR
    lea rax, [rel s_date_iso_vm]
    mov [r12 + VAL_DATA], rax
    mov qword [r12 + VAL_LEN], 24
.ret:
    add rsp, 72
    pop r12
    pop rbx
    ret

; vm_is_internal_key(rdi=ptr, rsi=len) -> eax (1 if VM-internal hidden slot, 0 otherwise)
; Preserves rcx, rdx, r8, r9, r10, r11, rdi, rsi so callers need not spill loop state.
vm_is_internal_key:
    test rsi, rsi
    jz .no
    cmp byte [rdi], 1           ; unique Symbol property key ("\x01s<id>") — non-enumerable!
    je .ret_yes
    cmp rsi, 2
    jb .no
    cmp rsi, 10
    ja .no
    cmp word [rdi], '__'
    jne .no
    push rcx
    push rdx
    push r8
    push r9
    push r10
    push r11
    push rdi
    push rsi
    lea r10, [rel .ik_tbl]
.lp:
    movzx r11d, byte [r10]
    test r11d, r11d
    jz .not_found
    inc r10
    cmp rsi, r11
    jne .nxt
    xor ecx, ecx
.cmp_l:
    cmp rcx, r11
    jae .found
    mov al, [rdi + rcx]
    cmp al, [r10 + rcx]
    jne .nxt
    inc rcx
    jmp .cmp_l
.nxt:
    add r10, r11
    jmp .lp
.found:
    pop rsi
    pop rdi
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdx
    pop rcx
    mov eax, 1
    ret
.not_found:
    pop rsi
    pop rdi
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdx
    pop rcx
.no:
    xor eax, eax
    ret
.ret_yes:
    mov eax, 1
    ret

section .rodata
.ik_tbl:
    db 9,  "__proto__"
    db 8,  "__ctor__"
    db 9,  "__super__"
    db 8,  "__ptgt__"
    db 8,  "__prim__"
    db 7,  "__ce_up"
    db 3,  "__v"
    db 5,  "__err"
    db 7,  "__on_ok"
    db 8,  "__on_err"
    db 8,  "__next_p"
    db 9,  "__stopped"
    db 9,  "__immstop"
    db 4,  "__cb"
    db 4,  "__et"
    db 7,  "__rules"
    db 8,  "__mse_id"
    db 7,  "__isaud"
    db 4,  "__dc"
    db 8,  "__opened"
    db 7,  "__cname"
    db 7,  "__sname"
    db 5,  "__url"
    db 8,  "__method"
    db 10, "__canvasId"
    db 0
section .text
