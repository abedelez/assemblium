; src/js/es_std.asm - ES2022+ Standard Library, Full DOM/Events API, & Phase 6 JS Bindings
; 100% Pure x86-64 NASM Assembly - Zero C, zero libc, zero external libraries.
;
; Implements:
;   - Symbol (Symbol(), Symbol.for, Symbol.keyFor, Symbol.iterator, Symbol.toStringTag)
;   - Proxy & Reflect (get, set, has, deleteProperty, apply, construct, ownKeys)
;   - WeakMap & WeakSet (.get, .set, .has, .delete)
;   - BigInt (BigInt(n), toString, arithmetic helpers)
;   - Object.* (create, assign, keys, values, entries, fromEntries, freeze, isFrozen,
;               seal, is, defineProperty, getOwnPropertyDescriptor, getOwnPropertyNames,
;               getPrototypeOf, setPrototypeOf, hasOwn) + Object.prototype.*
;   - Function.prototype.call, .apply, .bind (for both JVT_FN and JVT_NATIVE_FN!)
;   - Full Array.prototype.* (shift, unshift, splice, concat, indexOf, lastIndexOf,
;     includes, find, findIndex, some, every, reduce, reduceRight, sort, reverse,
;     flat, fill, at, toString) + Array.from, Array.of, Array(n)
;   - Full String.prototype.* (substring, substr, lastIndexOf, includes, startsWith,
;     endsWith, trimStart, trimEnd, replaceAll, search, repeat, padStart, padEnd,
;     concat, at, toString) + String.fromCharCode, String.fromCodePoint, String(x)
;   - Number.*, Number.prototype.toString(radix 2..36), toFixed, isNaN, isFinite, Boolean
;   - Error / TypeError / RangeError / SyntaxError / ReferenceError subclasses
;   - Promise.all, Promise.race, Promise.allSettled, queueMicrotask, MessageChannel
;   - AbortController, Headers, Response, XMLHttpRequest, Date, performance.now()
;   - history.pushState/replaceState, location, sessionStorage, setInterval/clearInterval
;   - Full DOM APIs (createTextNode, createComment, createDocumentFragment, insertBefore,
;     replaceChild, cloneNode, remove, contains, nodeType/nodeName/tagName/parentNode/
;     childNodes/children/firstChild/lastChild/nextSibling/previousSibling/nodeValue/data,
;     setAttributeNS/removeAttribute/hasAttribute/dataset/style/outerHTML/getBoundingClientRect,
;     matches/closest) + real bubbling/capturing Event & CustomEvent
;   - Phase 6 Bindings: RTCPeerConnection/RTCDataChannel (webrtc_*),
;     navigator.serviceWorker/caches (sw_*), indexedDB (storage_idb_*)

%include "syscall.inc"
%include "abi.inc"

extern mem_alloc_pages, mem_free_pages, mem_copy, mem_zero
extern arena_strdup
extern sys_write_all, sys_now_us, sys_getrandom
extern str_len, str_eq, str_eq_ci, str_casecmp, str_find_substr
extern i64_to_dec, u64_to_hex, dec_to_i64, hex_to_u64, url_parse, url_resolve
extern http_fetch, http_response_free
extern dom_create_node, dom_append_child, dom_remove_child, dom_tag_from_name, dom_tag_name
extern dom_get_attr, dom_set_attr, dom_get_by_id, dom_query_selector, dom_query_selector_all
extern dom_node_matches_simple, dom_get_text_content, dom_set_text_content
extern dom_set_inner_html, dom_get_outer_html
extern dom_get_shadow_root, dom_get_shadow_host
extern css_parse_inline_prop, css_parse_color, css_eval_media
extern regex_find, regex_replace

; VM exports from src/js/vm.asm
extern vm_arena_alloc, vm_arena_strdup, vm_set_error
extern val_copy, val_set_null, val_set_js_null, val_is_truthy
extern val_to_int, val_to_f64, val_to_str, vm_val_eq, vm_val_strict_eq
extern vm_hobj_new, vm_hobj_get, vm_hobj_set, vm_hobj_define, vm_hobj_delete, vm_hobj_has_own, vm_hobj_get_raw, vm_is_internal_key
extern vm_harr_new, vm_harr_push, vm_harr_pop, vm_harr_get, vm_harr_set, vm_harr_join
extern vm_promise_wrap, vm_promise_make_rejected, vm_promise_settle, vm_promise_then_catch
extern vm_enqueue_mt, vm_drain_microtasks
extern js_call_fn, js_call_val, js_fire_ev_and_prop, vm_get_fn_obj, vm_get_node_expando, vm_node_has_accessor, vm_get_builtin_expando, vm_attach_shadow
extern json_parse_str, json_stringify_val, vm_notify_mutation, map_js_style_prop, vm_dom_style_update
extern vm_exec_arr, vm_exec_str
extern vm_exec_map_method, vm_exec_set_method, vm_exec_regexp_method, vm_exec_promise_ns, vm_gen_step, vm_exec_classlist
extern g_js_trace, g_js_timed_out

; Phase 6 Subsystem Externs (sw.asm, storage.asm, webrtc.asm)
extern sw_register, sw_has_worker, sw_cache_put, sw_cache_match
extern storage_idb_open, storage_idb_put, storage_idb_get, storage_idb_delete, storage_idb_getall
extern webrtc_create_peer, webrtc_create_offer, webrtc_create_answer
extern webrtc_set_remote_desc, webrtc_create_channel
extern webrtc_connect_step, webrtc_send, webrtc_recv, webrtc_get_state, webrtc_close

; Phase 8 (v0.8.0) Subsystem Externs (webgpu.asm, extensions.asm, mp4.asm)
extern webgpu_has_avx2, webgpu_request_adapter, webgpu_request_device
extern webgpu_create_shader, webgpu_create_pipeline
extern webgpu_create_buffer, webgpu_write_buffer
extern webgpu_dispatch, webgpu_present_canvas
extern ext_storage_set, ext_storage_get, ext_get_blocked_count, ext_get_loaded_count
extern mp4_video_control, mp4_video_get_state
extern mse_create, mse_is_type_supported, mse_append_buffer, mse_bind_node

; ============================================================================
; Shared VM Constants (must stay synchronized with src/js/vm.asm)
; ============================================================================
%define JVT_NULL            0
%define JVT_INT             1
%define JVT_STR             2
%define JVT_BOOL            3
%define JVT_NODE            4
%define JVT_FN              5
%define JVT_OBJ             6
%define JVT_FLOAT           7
%define JVT_HOBJ            8
%define JVT_ARR             9
%define JVT_BYTES           10
%define JVT_CTX2D           11
%define JVT_WASM            12
%define JVT_WS              13
%define JVT_WEBGL           14
%define JVT_AUDIOCTX        15
%define JVT_SYMBOL          16
%define JVT_BIGINT          17
%define JVT_NATIVE_FN       18
%define JVT_ACCESSOR        19

; Extra internal DOM node types (beyond abi.inc NODE_ELEMENT=1, NODE_TEXT=2, NODE_DOCUMENT=3)
%define NODE_COMMENT        4
%define NODE_FRAGMENT       5

; Built-in OBJ_* IDs
%define OBJ_DOCUMENT        1
%define OBJ_CONSOLE         2
%define OBJ_STYLE           3
%define OBJ_MATH            5
%define OBJ_JSON            6
%define OBJ_WINDOW          7
%define OBJ_CLASSLIST       9
%define OBJ_LOCALSTORAGE    16
%define OBJ_PROMISE_CTOR    21
%define OBJ_MAP_CTOR        22
%define OBJ_SET_CTOR        23
%define OBJ_REGEXP_CTOR     27
%define OBJ_OBJECT_NS       34
%define OBJ_ARRAY_NS        35
%define OBJ_SYMBOL_CTOR     36
%define OBJ_PROXY_CTOR      37
%define OBJ_REFLECT_NS      38
%define OBJ_WEAKMAP_CTOR    39
%define OBJ_WEAKSET_CTOR    40
%define OBJ_BIGINT_CTOR     41
%define OBJ_ERROR_CTOR      42
%define OBJ_TYPEERROR_CTOR  43
%define OBJ_RANGEERROR_CTOR 44
%define OBJ_SYNTAXERR_CTOR  45
%define OBJ_REFERROR_CTOR   46
%define OBJ_STRING_CTOR     47
%define OBJ_NUMBER_CTOR     48
%define OBJ_BOOLEAN_CTOR    49
%define OBJ_FUNCTION_CTOR   50
%define OBJ_DATE_CTOR       51
%define OBJ_PERF_NS         52
%define OBJ_MSGCHAN_CTOR    53
%define OBJ_ABORTCTRL_CTOR  54
%define OBJ_HEADERS_CTOR    55
%define OBJ_RESPONSE_CTOR   56
%define OBJ_XHR_CTOR        57
%define OBJ_EVENT_CTOR      58
%define OBJ_CUSTOMEV_CTOR   59
%define OBJ_HISTORY_NS      60
%define OBJ_LOCATION_NS     61
%define OBJ_SESSIONSTORAGE  62
%define OBJ_NAVIGATOR_NS    63
%define OBJ_SERVICEWORKER   64
%define OBJ_CACHES_NS       65
%define OBJ_INDEXEDDB_NS    66
%define OBJ_RTCPC_CTOR      67
%define OBJ_DATASET         68
%define OBJ_QUEUEMT_FN      69
%define OBJ_SETINTERVAL_FN  70
%define OBJ_CLEARINTERVAL_F 71
%define OBJ_CLEARTIMEOUT_FN 72
%define OBJ_CANCELRAF_FN    73
%define OBJ_ISNAN_FN        74
%define OBJ_ISFINITE_FN     75
%define OBJ_ENC_URIC_FN     76
%define OBJ_DEC_URIC_FN     77
%define OBJ_ENC_URI_FN      78
%define OBJ_DEC_URI_FN      79
%define OBJ_DOMPARSER_CTOR  80
%define OBJ_NODE_CTOR       81
%define OBJ_ELEMENT_CTOR    82
%define OBJ_HTMLEL_CTOR     83
%define OBJ_DOCUMENT_CTOR   84
%define OBJ_WINDOW_CTOR     85
%define OBJ_TEXTENC_CTOR    86
%define OBJ_TEXTDEC_CTOR    87
%define OBJ_DOCFRAG_CTOR    88
%define OBJ_SHADOW_CTOR     89
%define OBJ_NAVIGATOR_GPU   91
%define OBJ_CHROME_NS       92
%define OBJ_CHROME_STORAGE  93
%define OBJ_CHROME_LOCAL    94
%define OBJ_CHROME_DNR      95
%define OBJ_CHROME_RUNTIME  96
%define OBJ_CUSTOMELEMS     97
%define OBJ_MEDIASOURCE_CTOR 98
%define OBJ_TRUSTEDTYPES    99
%define OBJ_RESIZEOBS_CTOR  100
%define OBJ_INTEROBS_CTOR   101
%define OBJ_STRUCTCLONE_FN  102
%define OBJ_EVENTTARGET_CTOR 103
%define OBJ_ABORTSIG_CTOR   104
%define OBJ_IMAGE_CTOR      105
%define OBJ_AUDIO_CTOR      106
%define OBJ_MATCHMEDIA_FN   107
%define OBJ_DOC_ALL         108
%define OBJ_URL_CTOR        28      ; matches src/js/vm.asm!
%define OBJ_FORMDATA_CTOR   30      ; matches src/js/vm.asm!

; First-class native function IDs (JVT_NATIVE_FN)
%define NFN_OBJ_HASOWN      1
%define NFN_OBJ_TOSTRING    2
%define NFN_OBJ_VALUEOF     3
%define NFN_ARR_SLICE       4
%define NFN_ARR_PUSH        5
%define NFN_ARR_POP         6
%define NFN_ARR_SHIFT       7
%define NFN_ARR_UNSHIFT     8
%define NFN_ARR_SPLICE      9
%define NFN_ARR_CONCAT      10
%define NFN_ARR_JOIN        11
%define NFN_ARR_INDEXOF     12
%define NFN_ARR_MAP         13
%define NFN_ARR_FILTER      14
%define NFN_ARR_FOREACH     15
%define NFN_ARR_REDUCE      16
%define NFN_ARR_SOME        17
%define NFN_ARR_EVERY       18
%define NFN_ARR_FIND        19
%define NFN_STR_SLICE       20
%define NFN_STR_SPLIT       21
%define NFN_STR_REPLACE     22
%define NFN_STR_INDEXOF     23
%define NFN_STR_TRIM        24
%define NFN_FN_CALL         25
%define NFN_FN_APPLY        26
%define NFN_FN_BIND         27
%define NFN_FN_TOSTRING     28
%define NFN_PROM_THEN       29
%define NFN_MSG_DISPATCH    30      ; internal microtask helper for MessageChannel
%define NFN_IDB_NOOP        31
%define NFN_OBJ_ASSIGN      32
%define NFN_OBJ_KEYS        33
%define NFN_OBJ_IS          34
%define NFN_OBJ_CREATE      35
%define NFN_OBJ_DEFPROP     36
%define NFN_ARR_ISARRAY     37
%define NFN_PERF_NOW        38
%define NFN_DATE_NOW        39
%define NFN_OBJ_FREEZE      40
%define NFN_OBJ_GETPROTO    41
%define NFN_OBJ_SETPROTO    42
%define NFN_DOMPARSER_PARSE 43
%define NFN_ERR_TOSTRING    44
%define NFN_MAP_GET         45
%define NFN_MAP_SET         46
%define NFN_MAP_HAS         47
%define NFN_MAP_DELETE      48
%define NFN_MAP_CLEAR       49
%define NFN_SET_ADD         50
%define NFN_SET_HAS         51
%define NFN_SET_DELETE      52
%define NFN_SET_CLEAR       53
%define NFN_REGEXP_EXEC     54
%define NFN_REGEXP_TEST     55
%define NFN_PROM_RESOLVE    56
%define NFN_PROM_REJECT     57
%define NFN_SYM_FOR         58
%define NFN_SYM_KEYFOR      59
%define NFN_JSON_PARSE      60
%define NFN_JSON_STRINGIFY  61
%define NFN_WGPU_REQ_DEV    62
%define NFN_WGPU_SHADER     63
%define NFN_WGPU_RPIPE      64
%define NFN_WGPU_CPIPE      65
%define NFN_WGPU_BUF        66
%define NFN_WGPU_ENC        67
%define NFN_WGPU_WRITE_BUF  68
%define NFN_WGPU_SUBMIT     69
%define NFN_WGPU_CTX_CFG    70
%define NFN_WGPU_CTX_TEX    71
%define NFN_WGPU_TEX_VIEW   72
%define NFN_WGPU_BEGIN_RP   73
%define NFN_WGPU_BEGIN_CP   74
%define NFN_WGPU_FINISH     75
%define NFN_WGPU_PASS_PIPE  76
%define NFN_WGPU_RP_DRAW    77
%define NFN_WGPU_CP_DISP    78
%define NFN_WGPU_NOOP       79
; v0.10.0 Web Platform Native Functions (80..93)
%define NFN_V10_FIRST       80
%define NFN_TEXTENC_ENCODE  80
%define NFN_TEXTDEC_DECODE  81
%define NFN_ET_ADD          82
%define NFN_ET_REM          83
%define NFN_ET_DISP         84
%define NFN_MSE_ADDSB       85
%define NFN_MSE_END         86
%define NFN_SB_APPEND       87
%define NFN_TT_HTML         88
%define NFN_TT_SCRIPT       89
%define NFN_TT_URL          90
%define NFN_OBS_OBSERVE     91
%define NFN_EMPTY_ARR       92
%define NFN_NOOP            93
%define NFN_NUM_ISFINITE    94
%define NFN_NUM_ISNAN       95
%define NFN_NUM_ISINT       96
%define NFN_NUM_ISSAFEINT   97
%define NFN_MATH_TRUNC      98
%define NFN_BIGINT_ASUINT   99
%define NFN_ARR_ITER        100
%define NFN_ITER_NEXT       101
%define NFN_ITER_SELF       102
%define NFN_OBJ_DEFPROPS    103
%define NFN_V10_LAST        103
%define NFN_PROM_CATCH      104
%define NFN_PROM_FINALLY    105
%define NFN_DATE_TIME       106
%define NFN_DATE_YEAR       107
%define NFN_DATE_MONTH      108
%define NFN_DATE_DATE       109
%define NFN_DATE_DAY        110
%define NFN_DATE_HOURS      111
%define NFN_DATE_MINS       112
%define NFN_DATE_SECS       113
%define NFN_DATE_MS         114
%define NFN_DATE_TZ         115
%define NFN_DATE_ISO        116
%define NFN_DATE_SET        117
%define NFN_TW_PARENT       118
%define NFN_TW_FIRST        119
%define NFN_TW_LAST         120
%define NFN_TW_NEXTSIB      121
%define NFN_TW_PREVSIB      122
%define NFN_TW_NEXTNODE     123
%define NFN_TW_PREVNODE     124
%define NFN_IMPL_HTMLDOC    125
%define NFN_DOM_FIRST       126
%define NFN_DOM_APPEND      126
%define NFN_DOM_REMOVE_CH   127
%define NFN_DOM_INSERT_BEF  128
%define NFN_DOM_REPLACE_CH  129
%define NFN_DOM_CLONE       130
%define NFN_DOM_CONTAINS    131
%define NFN_DOM_GET_ROOT    132
%define NFN_DOM_HAS_ATTR    133
%define NFN_DOM_GET_ATTR    134
%define NFN_DOM_SET_ATTR    135
%define NFN_DOM_REM_ATTR    136
%define NFN_DOM_QS          137
%define NFN_DOM_QSA         138
%define NFN_DOM_CLOSEST     139
%define NFN_DOM_MATCHES     140
%define NFN_DOM_GBCR        141
%define NFN_DOM_ADD_EV      142
%define NFN_DOM_REM_EV      143
%define NFN_DOM_DISP_EV     144
%define NFN_DOM_REMOVE      145
%define NFN_DOM_ATTACH_SH   146
%define NFN_DOM_HAS_ATTRS   147
%define NFN_DOM_LAST        147
%define NFN_OBJ_SEAL        148
%define NFN_EV_COMPOSED_PATH 149
%define NFN_GEN_NEXT        150
%define NFN_GEN_THROW       151
%define NFN_GEN_RETURN      152
%define NFN_GEN_ITER        153
%define NFN_CL_ADD          154
%define NFN_CL_REM          155
%define NFN_CL_TOG          156
%define NFN_CL_CONT         157
%define NFN_DOM_CANPLAY     158
; Standard W3C DOM prototype accessor native getters/setters (200..235)
%define NFN_DOM_GET_FIRST   200
%define NFN_DOM_GET_LAST    223
%define NFN_DOM_SET_FIRST   230
%define NFN_DOM_SET_LAST    235
%define ACC_NATIVE_BIT      0x40000000

; Custom Elements registry entry (48 bytes, max 1024)
%define CE_NAME_PTR         0       ; qword
%define CE_NAME_LEN         8       ; dword
%define CE_PROTO_ID         12      ; dword (-1 if none)
%define CE_CTOR_VAL         16      ; JsVal (24 bytes)
%define CE_ACTIVE           40      ; dword
%define CE_ENTRY_SIZE       48
%define CE_MAX_DEFS         2048

; WebGPU recorded command slot (32 bytes, 16 slots in .bss)
%define WGCMD_KIND          0       ; dword: 0=none, 1=render, 2=compute
%define WGCMD_PIPE          4       ; dword
%define WGCMD_CANVAS        8       ; dword
%define WGCMD_WX            12      ; dword
%define WGCMD_WY            16      ; dword
%define WGCMD_WZ            20      ; dword
%define WGCMD_DRAWN         24      ; dword
%define WGCMD_SIZE          32

; Well-known Symbol IDs (1..4 reserved at VM init)
%define SYM_ITERATOR        1
%define SYM_TOSTRINGTAG     2
%define SYM_HASINSTANCE     3
%define SYM_TOPRIMITIVE     4

; JsVal (24 bytes)
%define VAL_TYPE            0
%define VAL_EXTRA           4
%define VAL_DATA            8
%define VAL_LEN             16
%define VAL_SIZE            24

; PF_FRAME (must match src/js/vm.asm)
%define PF_ARGS             0       ; 16 * 24 = 384
%define PF_OBJ              384     ; 24
%define PF_LV               408     ; 24
%define PF_MPTR             432     ; 8
%define PF_MLEN             440     ; 8
%define PF_ARGC             448     ; 8
%define PF_P1               456     ; 8
%define PF_L1               464     ; 8
%define PF_P2               472     ; 8
%define PF_L2               480     ; 8
%define PF_IS_NEW           488     ; 4
%define PF_SCRATCH          520     ; 1024
%define PF_FRAME            1552

; Heap Object Flags & Layout (must match src/js/vm.asm)
%define OBJF_ACTIVE         0x01
%define OBJF_PROMISE        0x02
%define OBJF_RESPONSE       0x04
%define OBJF_SELF_RESOLVE   0x08
%define OBJF_REJECTED       0x20
%define OBJF_PENDING        0x40
%define OBJF_CLASS          0x80
%define OBJF_MAP            0x100
%define OBJF_SET            0x200
%define OBJF_REGEXP         0x400
%define OBJF_ARRAYBUF       0x8000
%define OBJF_ITER           0x40000000
%define OBJF_PROXY          0x00010000
%define OBJF_WEAKMAP        0x00020000
%define OBJF_WEAKSET        0x00040000
%define OBJF_FROZEN         0x00080000
%define OBJF_ERROR          0x00100000
%define OBJF_EVENT          0x00200000
%define OBJF_MSGPORT        0x00400000
%define OBJF_ABORTCTRL      0x00800000
%define OBJF_HEADERS        0x01000000
%define OBJF_XHR            0x02000000
%define OBJF_RTCPC          0x04000000
%define OBJF_RTCDC          0x08000000
%define OBJF_SWCACHE        0x10000000
%define OBJF_IDBDB          0x20000000
%define OBJF_IDBSTORE       0x40000000
%define OBJF_DATE           0x80000000

%define PROP_KEY_PTR        0
%define PROP_KEY_LEN        8
%define PROP_VAL            16
%define PROP_SIZE           40
%define HOBJ_PROP_COUNT     0
%define HOBJ_FLAGS          4
%define HOBJ_EXTRA          8
%define HOBJ_EXTRA2         16
%define HOBJ_PROPS_PTR      24
%define HOBJ_PROP_CAP       32
%define HOBJ_PAD            36
%define HOBJ_INLINE         40
%define HOBJ_SIZE           688
%define HOBJ_INIT_CAP       16
%define VM_MAX_OBJS         1048576

%define HARR_LEN            0
%define HARR_CAP            4
%define HARR_DATA           8
%define HARR_FLAGS          16
%define HARR_ALLOC_SZ       20
%define HARR_RAW_ID         24
%define HARR_EXP_OBJ        28
%define HARR_SIZE           32
%define VM_ARRS_PTR         496
%define VM_ARRS_CAP         504

; JsFunc layout (must match src/js/vm.asm)
%define FN_NAME             0
%define FN_NAME_LEN         32
%define FN_PARAM_COUNT      36
%define FN_BODY_PTR         40
%define FN_BODY_LEN         48
%define FN_PARAMS           56
%define FN_ENV_ID           312
%define FN_FLAGS            316
%define FN_OBJ_ID           320
%define FN_REST_IDX         324
%define FN_BOUND_TARGET     328
%define FN_BOUND_ARGS       332
%define FN_BOUND_THIS       336
%define FN_PARAM_SRC_PTR    360
%define FN_PARAM_SRC_LEN    368
%define FN_BOUND_IS_NAT     376
%define FN_SIZE             384
%define FN_FLAG_BOUND       16
%define VM_MAX_FUNCS        1048576

; JsTimer layout (32 bytes, max 512)
%define TMR_ACTIVE          0
%define TMR_FN_IDX          4
%define TMR_DUE_MS          8
%define TMR_INTERVAL_MS     16
%define TMR_ID              24
%define TMR_IS_INTERVAL     28
%define TMR_SIZE            32
%define VM_MAX_TIMERS       512

; Generalized DOM Event Listener layout (32 bytes, max 4096)
%define EVL_NODE            0       ; dword (node_idx, -1=document, -2=window)
%define EVL_FN              4       ; dword (fn_idx)
%define EVL_FLAGS           8       ; dword (bit0=capture, bit1=once, bit2=is_native)
%define EVL_TYPE_LEN        12      ; dword
%define EVL_TYPE_PTR        16      ; qword
%define EVL_ACTIVE          24      ; dword
%define EVL_SIZE            32
%define VM_MAX_EV_LSTS      4096

; Symbol Table entry (24 bytes, max 256)
%define SYM_DESC_PTR        0
%define SYM_DESC_LEN        8
%define SYM_IS_REG          16
%define SYM_SIZE            24
%define VM_MAX_SYMS         256

; JsVm Offsets (must match src/js/vm.asm!)
%define VM_DOC              0
%define VM_ERROR            36
%define VM_FN_COUNT         56
%define VM_ERR_MSG          168
%define VM_ERR_LEN          232
%define VM_RAF_FN           264
%define VM_THROW_VAL        288
%define VM_THIS_VAL         312
%define VM_WINDOW_OBJ       372
%define VM_PROTO_OBJ        376
%define VM_PROTO_ARR        380
%define VM_PROTO_STR        384
%define VM_PROTO_FN         388
%define VM_PROTO_NUM        392
%define VM_PROTO_ERR        396
%define VM_PROTO_EVT        400
%define VM_PROTO_NODE       404
%define VM_SYM_COUNT        408
%define VM_EV_LST_COUNT     412
%define VM_NEXT_TMR_ID      460
%define VM_DOC_OBJ          464
%define VM_HISTORY_IDX      468
%define VM_READY_STATE      472
%define VM_ASYNC_CTX        476
%define VM_ASYNC_SUSP       480
%define VM_ASYNC_STEP       484
%define VM_ASYNC_RESUME     488
%define VM_CUR_CTOR         336
%define VM_NEW_TARGET       492
%define VM_FUNCS_OFF        898809600
%define VM_TIMERS_OFF       101188736
; (array descriptors live in growable [rbx + VM_ARRS_PTR])
%define VM_EV_LSTS_OFF      109881088
%define VM_SYMS_OFF         110274304
%define VM_OBJS_OFF         110280448

; sessionStorage entry (320 bytes, 64 entries in .bss)
%define SS_ACTIVE           0
%define SS_KEY_LEN          4
%define SS_VAL_LEN          8
%define SS_KEY              16
%define SS_VAL              80
%define SS_ENTRY_SIZE       320
%define SS_MAX_ENTRIES      64

section .rodata

align 8
es_f64_1000:        dq 0x408F400000000000       ; 1000.0
es_f64_nan:         dq 0x7FF8000000000000       ; NaN
es_f64_inf:         dq 0x7FF0000000000000       ; +Infinity
es_f64_e:           dq 0x4005BF0A8B145769       ; Math.E
es_f64_ln2:         dq 0x3FE62E42FEFA39EF       ; Math.LN2
es_f64_sqrt2:       dq 0x3FF6A09E667F3BCC       ; Math.SQRT2
es_f64_max_u32:     dq 0x41F0000000000000       ; 2^32
es_f64_max_val:     dq 0x7FEFFFFFFFFFFFFF       ; Number.MAX_VALUE
es_f64_min_val:     dq 0x0000000000000001       ; Number.MIN_VALUE
es_f64_neg_inf:     dq 0xFFF0000000000000       ; -Infinity
es_f64_epsilon:     dq 0x3CB0000000000000       ; Number.EPSILON

; ES spec .length for NFN_ID 0..61
es_nfn_len_tbl:
    db 0 ; 0
    db 1, 0, 0 ; 1..3: hasOwnProperty, toString, valueOf
    db 2, 1, 0, 0, 1, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 ; 4..19: Array.prototype.*
    db 2, 2, 2, 1, 0 ; 20..24: String.prototype.slice/split/replace/indexOf/trim
    db 1, 2, 1, 0 ; 25..28: Function.prototype.call/apply/bind/toString
    db 2, 0, 0 ; 29..31: Promise.prototype.then, msg, idb
    db 2, 1, 2, 2, 3, 1, 0, 0, 1, 1, 2, 2 ; 32..43: Object.*/Array.isArray/now/DOMParser
    db 0 ; 44: Error.prototype.toString
    db 1, 2, 1, 1, 0 ; 45..49: Map.prototype.get/set/has/delete/clear
    db 1, 1, 1, 0 ; 50..53: Set.prototype.add/has/delete/clear
    db 1, 1 ; 54..55: RegExp.prototype.exec/test
    db 1, 1 ; 56..57: Promise.resolve/reject
    db 1, 1 ; 58..59: Symbol.for/keyFor
    db 2, 3 ; 60..61: JSON.parse/stringify

; Global built-in names
s_Symbol:           db "Symbol", 0
s_Proxy:            db "Proxy", 0
s_Reflect:          db "Reflect", 0
s_WeakMap:          db "WeakMap", 0
s_WeakSet:          db "WeakSet", 0
s_BigInt:           db "BigInt", 0
s_Error:            db "Error", 0
s_TypeError:        db "TypeError", 0
s_RangeError:       db "RangeError", 0
s_SyntaxError:      db "SyntaxError", 0
s_ReferenceError:   db "ReferenceError", 0
s_String:           db "String", 0
s_Number:           db "Number", 0
s_Boolean:          db "Boolean", 0
s_Function:         db "Function", 0
s_Date:             db "Date", 0
s_performance:      db "performance", 0
s_MessageChannel:   db "MessageChannel", 0
s_AbortController:  db "AbortController", 0
s_Headers:          db "Headers", 0
s_Response:         db "Response", 0
s_XMLHttpRequest:   db "XMLHttpRequest", 0
s_Event:            db "Event", 0
s_CustomEvent:      db "CustomEvent", 0
s_history:          db "history", 0
s_location:         db "location", 0
s_sessionStorage:   db "sessionStorage", 0
s_navigator:        db "navigator", 0
s_caches:           db "caches", 0
s_indexedDB:        db "indexedDB", 0
s_RTCPeerConn:      db "RTCPeerConnection", 0
s_queueMicrotask:   db "queueMicrotask", 0
s_setInterval:      db "setInterval", 0
s_clearInterval:    db "clearInterval", 0
s_clearTimeout:     db "clearTimeout", 0
s_cancelRAF:        db "cancelAnimationFrame", 0
s_isNaN:            db "isNaN", 0
s_isFinite:         db "isFinite", 0
s_encURIC:          db "encodeURIComponent", 0
s_decURIC:          db "decodeURIComponent", 0
s_encURI:           db "encodeURI", 0
s_decURI:           db "decodeURI", 0
s_self:             db "self", 0
s_globalThis:       db "globalThis", 0
s_DOMParser:        db "DOMParser", 0
s_Image:            db "Image", 0
s_Audio:            db "Audio", 0
s_Node:             db "Node", 0
s_Element:          db "Element", 0
s_HTMLElement:      db "HTMLElement", 0
s_Document:         db "Document", 0
s_DocumentFragment: db "DocumentFragment", 0
s_ShadowRoot:       db "ShadowRoot", 0
s_URL:              db "URL", 0
s_FormData:         db "FormData", 0
s_overrideMimeType: db "overrideMimeType", 0
s_next:             db "next", 0
s_throw_m:          db "throw", 0
s_return_m:         db "return", 0
s_done:             db "done", 0
s_Window:           db "Window", 0
s_TextEncoder:      db "TextEncoder", 0
s_TextDecoder:      db "TextDecoder", 0

; Method & Property names
s_prototype:        db "prototype", 0
s_dunder_proto:     db "__proto__", 0
s_hasOwnProperty:   db "hasOwnProperty", 0
s_toString:         db "toString", 0
s_valueOf:          db "valueOf", 0
s_call:             db "call", 0
s_apply:            db "apply", 0
s_bind:             db "bind", 0
s_slice:            db "slice", 0
s_push:             db "push", 0
s_pop:              db "pop", 0
s_shift:            db "shift", 0
s_unshift:          db "unshift", 0
s_splice:           db "splice", 0
s_concat:           db "concat", 0
s_join:             db "join", 0
s_indexOf:          db "indexOf", 0
s_lastIndexOf:      db "lastIndexOf", 0
s_includes:         db "includes", 0
s_find:             db "find", 0
s_findIndex:        db "findIndex", 0
s_some:             db "some", 0
s_every:            db "every", 0
s_map:              db "map", 0
s_filter:           db "filter", 0
s_reduce:           db "reduce", 0
s_reduceRight:      db "reduceRight", 0
s_forEach:          db "forEach", 0
s_sort:             db "sort", 0
s_reverse:          db "reverse", 0
s_flat:             db "flat", 0
s_fill:             db "fill", 0
s_at:               db "at", 0
s_from:             db "from", 0
s_of:               db "of", 0
s_isArray:          db "isArray", 0
s_substring:        db "substring", 0
s_substr:           db "substr", 0
s_startsWith:       db "startsWith", 0
s_endsWith:         db "endsWith", 0
s_trim:             db "trim", 0
s_trimStart:        db "trimStart", 0
s_trimEnd:          db "trimEnd", 0
s_trimLeft:         db "trimLeft", 0
s_trimRight:        db "trimRight", 0
s_replace:          db "replace", 0
s_replaceAll:       db "replaceAll", 0
s_search:           db "search", 0
s_repeat:           db "repeat", 0
s_padStart:         db "padStart", 0
s_padEnd:           db "padEnd", 0
s_split:            db "split", 0
s_fromCharCode:     db "fromCharCode", 0
s_fromCodePoint:    db "fromCodePoint", 0
s_toFixed:          db "toFixed", 0
s_isInteger:        db "isInteger", 0
s_isSafeInteger:    db "isSafeInteger", 0
s_asUintN:          db "asUintN", 0
s_sym_iter_key:     db "Symbol(Symbol.iterator)", 0
s_webidl_ctors:
    db "CharacterData",0,"Text",0,"Comment",0
    db "CDATASection",0,"ProcessingInstruction",0,"HTMLDocument",0
    db "HTMLTemplateElement",0,"HTMLSlotElement",0
    db "HTMLDivElement",0,"HTMLSpanElement",0,"HTMLScriptElement",0,"HTMLStyleElement",0
    db "HTMLAnchorElement",0,"HTMLImageElement",0,"HTMLInputElement",0,"HTMLButtonElement",0
    db "HTMLVideoElement",0,"HTMLAudioElement",0,"HTMLCanvasElement",0,"SVGElement",0
    db "MouseEvent",0,"KeyboardEvent",0,"UIEvent",0,"FocusEvent",0,"InputEvent",0
    db "PointerEvent",0,"MutationEvent",0,"CSSStyleSheet",0,0
s_parseInt:         db "parseInt", 0
s_parseFloat:       db "parseFloat", 0
s_MAX_SAFE_INT:     db "MAX_SAFE_INTEGER", 0
s_MIN_SAFE_INT:     db "MIN_SAFE_INTEGER", 0
s_NaN:              db "NaN", 0
s_POS_INF:          db "POSITIVE_INFINITY", 0
s_NEG_INF:          db "NEGATIVE_INFINITY", 0
s_MAX_VALUE:        db "MAX_VALUE", 0
s_MIN_VALUE:        db "MIN_VALUE", 0
s_EPSILON:          db "EPSILON", 0
s_Infinity:         db "Infinity", 0
s_isExtensible:     db "isExtensible", 0
s_constructor:      db "constructor", 0
s_exec:             db "exec", 0
s_test:             db "test", 0
s_parse:            db "parse", 0
s_stringify:        db "stringify", 0
s_Array:            db "Array", 0
s_Object:           db "Object", 0
s_Map:              db "Map", 0
s_Set:              db "Set", 0
s_Promise:          db "Promise", 0
s_RegExp:           db "RegExp", 0
s_tag_math:         db "[object Math]", 0
s_tag_json:         db "[object JSON]", 0
s_tag_regexp:       db "[object RegExp]", 0
s_tag_map:          db "[object Map]", 0
s_tag_set:          db "[object Set]", 0
s_colon_sp:         db ": ", 0
s_prim_key:         db "__prim__", 0
s_err_not_map:      db "Method Map.prototype called on incompatible receiver", 0
s_err_not_set:      db "Method Set.prototype called on incompatible receiver", 0
s_err_null_obj:     db "Cannot convert undefined or null to object", 0
s_err_not_obj:      db "Receiver is not an object", 0

; Object.* & Reflect.* & Symbol.*
s_keys:             db "keys", 0
s_values:           db "values", 0
s_entries:          db "entries", 0
s_fromEntries:      db "fromEntries", 0
s_assign:           db "assign", 0
s_create:           db "create", 0
s_freeze:           db "freeze", 0
s_isFrozen:         db "isFrozen", 0
s_seal:             db "seal", 0
s_is:               db "is", 0
s_defineProperty:   db "defineProperty", 0
s_defineProperties: db "defineProperties", 0
s_dispose:          db "dispose", 0
s_asyncIterator:    db "asyncIterator", 0
s_species:          db "species", 0
s_sym_disp_d:       db "Symbol.dispose", 0
s_sym_aiter_d:      db "Symbol.asyncIterator", 0
s_sym_spec_d:       db "Symbol.species", 0
s_defineProps:      db "defineProperties", 0
s_getOwnPropDesc:   db "getOwnPropertyDescriptor", 0
s_getOwnPropDescs:  db "getOwnPropertyDescriptors", 0
s_isConnected:      db "isConnected", 0
s_getOwnPropNames:  db "getOwnPropertyNames", 0
s_getOwnPropSyms:   db "getOwnPropertySymbols", 0
s_getPrototypeOf:   db "getPrototypeOf", 0
s_setPrototypeOf:   db "setPrototypeOf", 0
s_hasOwn:           db "hasOwn", 0
s_get:              db "get", 0
s_set:              db "set", 0
s_has:              db "has", 0
s_delete:           db "delete", 0
s_deleteProperty:   db "deleteProperty", 0
s_construct:        db "construct", 0
s_ownKeys:          db "ownKeys", 0
s_for:              db "for", 0
s_keyFor:           db "keyFor", 0
s_iterator:         db "iterator", 0
s_toStringTag:      db "toStringTag", 0
s_hasInstance:      db "hasInstance", 0
s_toPrimitive:      db "toPrimitive", 0
s_sym_iter_d:       db "Symbol.iterator", 0
s_sym_tag_d:        db "Symbol.toStringTag", 0
s_sym_inst_d:       db "Symbol.hasInstance", 0
s_sym_prim_d:       db "Symbol.toPrimitive", 0
s_value:            db "value", 0
s_writable:         db "writable", 0
s_enumerable:       db "enumerable", 0
s_configurable:     db "configurable", 0

; Promise / Timer / MessageChannel / Abort / Headers / XHR / Event
s_all:              db "all", 0
s_race:             db "race", 0
s_allSettled:       db "allSettled", 0
s_resolve:          db "resolve", 0
s_reject:           db "reject", 0
s_then:             db "then", 0
s_catch:            db "catch", 0
s_finally:          db "finally", 0
s_tfrag:            db "_tfrag", 0
s_now:              db "now", 0
s_getTime:          db "getTime", 0
s_dt_tbl:
    db NFN_DATE_TIME,  7,  "getTime"
    db NFN_DATE_TIME,  7,  "valueOf"
    db NFN_DATE_ISO,   11, "toISOString"
    db NFN_DATE_YEAR,  11, "getFullYear"
    db NFN_DATE_YEAR,  14, "getUTCFullYear"
    db NFN_DATE_MONTH, 8,  "getMonth"
    db NFN_DATE_MONTH, 11, "getUTCMonth"
    db NFN_DATE_DATE,  7,  "getDate"
    db NFN_DATE_DATE,  10, "getUTCDate"
    db NFN_DATE_DAY,   6,  "getDay"
    db NFN_DATE_DAY,   9,  "getUTCDay"
    db NFN_DATE_HOURS, 8,  "getHours"
    db NFN_DATE_HOURS, 11, "getUTCHours"
    db NFN_DATE_MINS,  10, "getMinutes"
    db NFN_DATE_MINS,  13, "getUTCMinutes"
    db NFN_DATE_SECS,  10, "getSeconds"
    db NFN_DATE_SECS,  13, "getUTCSeconds"
    db NFN_DATE_MS,    15, "getMilliseconds"
    db NFN_DATE_MS,    18, "getUTCMilliseconds"
    db NFN_DATE_TZ,    17, "getTimezoneOffset"
    db NFN_DATE_SET,   7,  "setTime"
    db NFN_DATE_SET,   8,  "setHours"
    db NFN_DATE_SET,   10, "setMinutes"
    db NFN_DATE_SET,   10, "setSeconds"
    db NFN_DATE_SET,   15, "setMilliseconds"
    db NFN_DATE_SET,   11, "setFullYear"
    db NFN_DATE_SET,   8,  "setMonth"
    db NFN_DATE_SET,   7,  "setDate"
    db 0
s_toISOString:      db "toISOString", 0
s_iso_stub:         db "2026-01-01T00:00:00.000Z", 0
s_port1:            db "port1", 0
s_port2:            db "port2", 0
s_postMessage:      db "postMessage", 0
s_onmessage:        db "onmessage", 0
s_data:             db "data", 0
s_signal:           db "signal", 0
s_aborted:          db "aborted", 0
s_abort:            db "abort", 0
s_append:           db "append", 0
s_status:           db "status", 0
s_statusText:       db "statusText", 0
s_ok:               db "ok", 0
s_headers:          db "headers", 0
s_open:             db "open", 0
s_send:             db "send", 0
s_setReqHeader:     db "setRequestHeader", 0
s_getRespHeader:    db "getResponseHeader", 0
s_getAllRespHdrs:   db "getAllResponseHeaders", 0
s_responseText:     db "responseText", 0
s_response:         db "response", 0
s_readyState:       db "readyState", 0
s_onload:           db "onload", 0
s_load_ev:          db "load", 0
s_complete_k:       db "complete", 0
s_natWidth_k:       db "naturalWidth", 0
s_natHeight_k:      db "naturalHeight", 0
s_onreadystatechg:  db "onreadystatechange", 0
s_onerror:          db "onerror", 0
s_responseURL:      db "responseURL", 0
s_status_ok_str:    db "OK", 0
s_ct_html:          db "text/html; charset=utf-8", 0
s_type:             db "type", 0
s_detail:           db "detail", 0
s_bubbles:          db "bubbles", 0
s_cancelable:       db "cancelable", 0
s_defaultPrevented: db "defaultPrevented", 0
s_target:           db "target", 0
s_currentTarget:    db "currentTarget", 0
s_preventDefault:   db "preventDefault", 0
s_stopPropagation:  db "stopPropagation", 0
s_stopImmProp:      db "stopImmediatePropagation", 0
s_composedPath:     db "composedPath", 0
s_dunder_stopped:   db "__stopped", 0
s_dunder_immstop:   db "__immstop", 0
s_message:          db "message", 0
s_name:             db "name", 0
s_stack:            db "stack", 0
s_warn:             db "warn", 0
s_error:            db "error", 0
s_info:             db "info", 0
s_debug:            db "debug", 0

; History / Location / Navigator / SessionStorage / Math extras
s_pushState:        db "pushState", 0
s_replaceState:     db "replaceState", 0
s_back:             db "back", 0
s_forward:          db "forward", 0
s_length:           db "length", 0
s_state:            db "state", 0
s_href:             db "href", 0
s_pathname:         db "pathname", 0
s_hash:             db "hash", 0
s_origin:           db "origin", 0
s_protocol:         db "protocol", 0
s_host:             db "host", 0
s_hostname:         db "hostname", 0
s_port:             db "port", 0
s_userAgent:        db "userAgent", 0
s_language:         db "language", 0
s_platform:         db "platform", 0
s_serviceWorker:    db "serviceWorker", 0
s_ua_val:           db "Assemblium/0.6.0 (Linux x86_64) PureASM", 0
s_lang_val:         db "en-US", 0
s_plat_val:         db "Linux x86_64", 0
s_getItem:          db "getItem", 0
s_setItem:          db "setItem", 0
s_removeItem:       db "removeItem", 0
s_clear:            db "clear", 0
s_key:              db "key", 0
s_pow:              db "pow", 0
s_trunc:            db "trunc", 0
s_sign:             db "sign", 0
s_clz32:            db "clz32", 0
s_random:           db "random", 0
s_E:                db "E", 0
s_LN2:              db "LN2", 0
s_SQRT2:            db "SQRT2", 0

; DOM Properties & Methods
s_createTextNode:   db "createTextNode", 0
s_createComment:    db "createComment", 0
s_getElementById:   db "getElementById", 0
s_createElement:    db "createElement", 0
s_importNode:       db "importNode", 0
s_adoptNode:        db "adoptNode", 0
s_createDocFrag:    db "createDocumentFragment", 0
s_createElNS:       db "createElementNS", 0
s_createEvent:      db "createEvent", 0
s_getElsByTag:      db "getElementsByTagName", 0
s_getElsByCls:      db "getElementsByClassName", 0
s_docElement:       db "documentElement", 0
s_head:             db "head", 0
s_activeElement:    db "activeElement", 0
s_defaultView:      db "defaultView", 0
s_complete:         db "complete", 0
s_loading:          db "loading", 0
s_interactive:      db "interactive", 0
s_tr_throw:         db "[JS] THROW ", 0
s_dunder_ctor_es:   db "__ctor__", 0
s_dunder_super_es:  db "__super__", 0
s_win_parent:       db "parent", 0
s_win_self:         db "self", 0
s_win_frames:       db "frames", 0
s_NodeFilter:       db "NodeFilter", 0
s_SHOW_ALL:         db "SHOW_ALL", 0
s_SHOW_ELEMENT:     db "SHOW_ELEMENT", 0
s_SHOW_TEXT:        db "SHOW_TEXT", 0
s_SHOW_COMMENT:     db "SHOW_COMMENT", 0
s_FILTER_ACCEPT:    db "FILTER_ACCEPT", 0
s_FILTER_REJECT:    db "FILTER_REJECT", 0
s_FILTER_SKIP:      db "FILTER_SKIP", 0
s_createTW:         db "createTreeWalker", 0
s_implementation:   db "implementation", 0
s_createHTMLDoc:    db "createHTMLDocument", 0
s_currentNode:      db "currentNode", 0
s_whatToShow:       db "whatToShow", 0
s_root_k:           db "root", 0
s_acceptNode:       db "acceptNode", 0
s_nextNode:         db "nextNode", 0
s_previousNode:     db "previousNode", 0
s_previousSibling:  db "previousSibling", 0
s_dom_nfn_names:
    dq s_appendChild,      11   ; 126
    dq s_removeChild,      11   ; 127
    dq s_insertBefore,     12   ; 128
    dq s_replaceChild,     12   ; 129
    dq s_cloneNode,        9    ; 130
    dq s_contains,         8    ; 131
    dq s_getRootNode,      11   ; 132
    dq s_hasAttribute,     12   ; 133
    dq s_getAttribute,     12   ; 134
    dq s_setAttribute,     12   ; 135
    dq s_removeAttribute,  15   ; 136
    dq s_querySelector,    13   ; 137
    dq s_querySelectorAll, 16   ; 138
    dq s_closest,          7    ; 139
    dq s_matches,          7    ; 140
    dq s_getBCR,           21   ; 141
    dq s_addEventListener, 16   ; 142
    dq s_removeEvLst,      19   ; 143
    dq s_dispatchEvent,    13   ; 144
    dq s_remove,           6    ; 145
    dq s_attachShadow_es,  12   ; 146
    dq s_hasAttributes,    13   ; 147
s_hasAttributes:    db "hasAttributes", 0
s_attachShadow_es:  db "attachShadow", 0
s_dp_textContent:   db "textContent", 0
s_dp_innerHTML:     db "innerHTML", 0
s_dp_id:            db "id", 0
s_dp_className:     db "className", 0
s_dp_class_attr:    db "class", 0
s_dp_slot:          db "slot", 0
s_dp_childElCnt:    db "childElementCount", 0
s_dp_empty:         db 0
s_characterData_es: db "characterData", 0
s_childList_es:     db "childList", 0
s_ok_es:            db "ok", 0
s_status_es:        db "status", 0
s_dom_get_nfn_names:
    dq s_parentNode,      10    ; 200
    dq s_parentElement,   13    ; 201
    dq s_firstChild,      10    ; 202
    dq s_lastChild,       9     ; 203
    dq s_nextSibling,     11    ; 204
    dq s_prevSibling,     15    ; 205
    dq s_childNodes,      10    ; 206
    dq s_dp_textContent,  11    ; 207
    dq s_nodeValue,       9     ; 208
    dq s_nodeType,        8     ; 209
    dq s_nodeName,        8     ; 210
    dq s_ownerDocument,   13    ; 211
    dq s_isConnected,     11    ; 212
    dq s_firstElChild,    17    ; 213
    dq s_lastElChild,     16    ; 214
    dq s_nextElSib,       18    ; 215
    dq s_prevElSib,       22    ; 216
    dq s_children,        8     ; 217
    dq s_dp_childElCnt,   17    ; 218
    dq s_dp_innerHTML,    9     ; 219
    dq s_outerHTML,       9     ; 220
    dq s_dp_id,           2     ; 221
    dq s_dp_className,    9     ; 222
    dq s_dp_slot,         4     ; 223
s_dom_set_nfn_names:
    dq s_dp_textContent,  11    ; 230
    dq s_nodeValue,       9     ; 231
    dq s_dp_innerHTML,    9     ; 232
    dq s_dp_id,           2     ; 233
    dq s_dp_className,    9     ; 234
    dq s_dp_slot,         4     ; 235
s_tr_ce_up:         db "[JS] CE.up ", 0
s_tr_ce_cc:         db "[JS] CE.cc ", 0
s_tr_ce_err:        db " ERR=", 0
s_tr_ce_def:        db "[JS] CE.define ", 0
s_tr_nl:            db 10
s_insertBefore:     db "insertBefore", 0
s_replaceChild:     db "replaceChild", 0
s_cloneNode:        db "cloneNode", 0
s_remove:           db "remove", 0
s_contains:         db "contains", 0
s_removeAttribute:  db "removeAttribute", 0
s_hasAttribute:     db "hasAttribute", 0
s_setAttributeNS:   db "setAttributeNS", 0
s_remAttributeNS:   db "removeAttributeNS", 0
s_removeEvLst:      db "removeEventListener", 0
s_dispatchEvent:    db "dispatchEvent", 0
s_matches:          db "matches", 0
s_closest:          db "closest", 0
s_getBCR:           db "getBoundingClientRect", 0
s_nodeType:         db "nodeType", 0
s_doc_hidden:       db "hidden", 0
s_doc_visState:     db "visibilityState", 0
s_doc_visible:      db "visible", 0
s_nodeName:         db "nodeName", 0
s_tagName:          db "tagName", 0
s_localName:        db "localName", 0
s_parentNode:       db "parentNode", 0
s_parentElement:    db "parentElement", 0
s_childNodes:       db "childNodes", 0
s_children:         db "children", 0
s_firstChild:       db "firstChild", 0
s_lastChild:        db "lastChild", 0
s_firstElChild:     db "firstElementChild", 0
s_lastElChild:      db "lastElementChild", 0
s_nextSibling:      db "nextSibling", 0
s_prevSibling:      db "previousSibling", 0
s_nextElSib:        db "nextElementSibling", 0
s_prevElSib:        db "previousElementSibling", 0
s_nodeValue:        db "nodeValue", 0
s_outerHTML:        db "outerHTML", 0
s_innerText:        db "innerText", 0
s_dataset:          db "dataset", 0
s_namespaceURI:     db "namespaceURI", 0
s_ownerDocument:    db "ownerDocument", 0
s_setProperty:      db "setProperty", 0
s_remProperty:      db "removeProperty", 0
s_getPropVal:       db "getPropertyValue", 0
s_cssText:          db "cssText", 0
s_checked:          db "checked", 0
s_disabled:         db "disabled", 0
s_click:            db "click", 0
s_focus:            db "focus", 0
s_blur:             db "blur", 0
s_querySelectorAll: db "querySelectorAll", 0
s_querySelector:    db "querySelector", 0
s_getAttribute:     db "getAttribute", 0
s_setAttribute:     db "setAttribute", 0
s_addEventListener: db "addEventListener", 0
s_appendChild:      db "appendChild", 0
s_removeChild:      db "removeChild", 0
s_getRootNode:      db "getRootNode", 0
s_load:             db "load", 0
s_readystatechange: db "readystatechange", 0
s_xhtml_ns:         db "http://www.w3.org/1999/xhtml", 0
s_hash_text:        db "#text", 0
s_hash_comment:     db "#comment", 0
s_hash_doc:         db "#document", 0
s_hash_frag:        db "#document-fragment", 0
s_data_dash:        db "data-", 0
s_style_attr:       db "style", 0
s_capture:          db "capture", 0
s_once:             db "once", 0
s_onclick:          db "onclick", 0
s_x:                db "x", 0
s_y:                db "y", 0
s_top:              db "top", 0
s_left:             db "left", 0
s_right:            db "right", 0
s_bottom:           db "bottom", 0
s_width:            db "width", 0
s_height:           db "height", 0
s_childList:        db "childList", 0
s_clientWidth:      db "clientWidth", 0
s_clientHeight:     db "clientHeight", 0
s_offsetWidth:      db "offsetWidth", 0
s_offsetHeight:     db "offsetHeight", 0
s_scrollWidth:      db "scrollWidth", 0
s_scrollHeight:     db "scrollHeight", 0
s_offsetTop:        db "offsetTop", 0
s_offsetLeft:       db "offsetLeft", 0
s_scrollTop:        db "scrollTop", 0
s_scrollLeft:       db "scrollLeft", 0
s_attributes:       db "attributes", 0
s_characterData:    db "characterData", 0
s_parseFromString:  db "parseFromString", 0
s_content:          db "content", 0
s_template:         db "template", 0
s_body:             db "body", 0
s_title:            db "title", 0
s_tmpl_open:        db "<template", 0
s_tmpl_close:       db "</template>", 0
s_iso_anchor:       db "2026-01-01T00:00:00.000Z", 0
s_encode:           db "encode", 0
s_decode:           db "decode", 0

; Phase 6 SW / Cache / IndexedDB / WebRTC method & prop names
s_register:         db "register", 0
s_put:              db "put", 0
s_match:            db "match", 0
s_add:              db "add", 0
s_toggle:           db "toggle", 0
s_createObjStore:   db "createObjectStore", 0
s_transaction:      db "transaction", 0
s_objectStore:      db "objectStore", 0
s_getAll:           db "getAll", 0
s_result:           db "result", 0
s_onsuccess:        db "onsuccess", 0
s_onupgradeneeded:  db "onupgradeneeded", 0
s_createOffer:      db "createOffer", 0
s_createAnswer:     db "createAnswer", 0
s_setLocalDesc:     db "setLocalDescription", 0
s_setRemoteDesc:    db "setRemoteDescription", 0
s_createDataChan:   db "createDataChannel", 0
s_connectStep:      db "connectStep", 0
s_close:            db "close", 0
s_connState:        db "connectionState", 0
s_iceConnState:     db "iceConnectionState", 0
s_ondatachannel:    db "ondatachannel", 0
s_connecting:       db "connecting", 0
s_failed:           db "failed", 0
s_channel:          db "channel", 0
s_dunder_dc:        db "__dc", 0
s_dunder_opened:    db "__opened", 0
s_onopen:           db "onopen", 0
s_id_key:           db "id", 0
s_sdp:              db "sdp", 0
s_label:            db "label", 0
s_offer:            db "offer", 0
s_answer:           db "answer", 0
s_connected:        db "connected", 0
s_new:              db "new", 0
s_closed:           db "closed", 0
s_recv_es:          db "recv", 0
s_dunder_cname:     db "__cname", 0
s_dunder_sname:     db "__sname", 0
s_dunder_url:       db "__url", 0
s_dunder_method:    db "__method", 0

; Object.prototype.toString tags
s_tag_obj:          db "[object Object]", 0
s_tag_arr:          db "[object Array]", 0
s_tag_str:          db "[object String]", 0
s_tag_num:          db "[object Number]", 0
s_tag_bool:         db "[object Boolean]", 0
s_tag_fn:           db "[object Function]", 0
s_tag_null:         db "[object Null]", 0
s_tag_undef:        db "[object Undefined]", 0
s_tag_sym:          db "[object Symbol]", 0
s_tag_bigint:       db "[object BigInt]", 0
s_tag_err:          db "[object Error]", 0
s_tag_node:         db "[object HTMLElement]", 0
s_tag_date:         db "[object Date]", 0
s_fn_src_str:       db "function () { [native code] }", 0
s_base36_digits:    db "0123456789abcdefghijklmnopqrstuvwxyz", 0
s_comma:            db ",", 0
s_empty:            db "", 0
s_slash:            db "/", 0
s_http_proto:       db "http:", 0
s_https_proto:      db "https:", 0
s_file_proto:       db "file:", 0
s_localhost_def:    db "http://localhost/", 0
s_sp:               db " "
s_nl:               db 10

; v0.8.0 WebGPU, Chrome MV3, and HTMLMediaElement strings
s_gpu:              db "gpu", 0
s_hasAVX2:          db "hasAVX2", 0
s_requestAdapter:   db "requestAdapter", 0
s_requestDevice:    db "requestDevice", 0
s_avx2:             db "avx2", 0
s_queue:            db "queue", 0
s_writeBuffer:      db "writeBuffer", 0
s_submit:           db "submit", 0
s_createShaderMod:  db "createShaderModule", 0
s_createRenderPipe: db "createRenderPipeline", 0
s_createCompPipe:   db "createComputePipeline", 0
s_createBuffer:     db "createBuffer", 0
s_createCmdEnc:     db "createCommandEncoder", 0
s_configure:        db "configure", 0
s_getCurrentTex:    db "getCurrentTexture", 0
s_createView:       db "createView", 0
s_dunder_canvasId:  db "__canvasId", 0
s_beginRenderPass:  db "beginRenderPass", 0
s_beginCompPass:    db "beginComputePass", 0
s_finish:           db "finish", 0
s_setPipeline:      db "setPipeline", 0
s_draw:             db "draw", 0
s_dispatchWg:       db "dispatchWorkgroups", 0
s_end_k:            db "end", 0
s_code_k:           db "code", 0
s_wgsl_def:         db "wgsl", 0
s_fragment_k:       db "fragment", 0
s_compute_k:        db "compute", 0
s_module_k:         db "module", 0
s_size_k:           db "size", 0
s_usage_k:          db "usage", 0
s_colorAttach:      db "colorAttachments", 0
s_view_k:           db "view", 0
s_chrome:           db "chrome", 0
s_storage_k:        db "storage", 0
s_local_k:          db "local", 0
s_runtime_k:        db "runtime", 0
s_dnr_k:            db "declarativeNetRequest", 0
s_getBlockedCnt:    db "getBlockedCount", 0
s_ext_id_val:       db "assemblium-mv3", 0
s_play_k:           db "play", 0
s_pause_k:          db "pause", 0
s_canPlayType_k:    db "canPlayType", 0
s_probably_k:       db "probably", 0
s_empty_k:          db 0
s_currentTime_k:    db "currentTime", 0
s_duration_k:       db "duration", 0
s_paused_k:         db "paused", 0
s_muted_k:          db "muted", 0
s_ended_k:          db "ended", 0
s_videoWidth_k:     db "videoWidth", 0
s_videoHeight_k:    db "videoHeight", 0

; v0.10.0 Web Components, MSE & Modern SPA Platform Strings
sv10_customElements: db "customElements", 0
sv10_MediaSource:    db "MediaSource", 0
sv10_trustedTypes:   db "trustedTypes", 0
sv10_ResizeObserver: db "ResizeObserver", 0
sv10_InterObserver:  db "IntersectionObserver", 0
sv10_structClone:    db "structuredClone", 0
sv10_EventTarget:    db "EventTarget", 0
sv10_AbortSignal:    db "AbortSignal", 0
s_mm_matchMedia:     db "matchMedia", 0
s_mm_media:          db "media", 0
s_mm_addListener:    db "addListener", 0
s_mm_remListener:    db "removeListener", 0
s_mm_remEvListener:  db "removeEventListener", 0
s_mm_doc_all:        db "all", 0
sv10_define:         db "define", 0
sv10_whenDefined:    db "whenDefined", 0
sv10_isTypeSupp:     db "isTypeSupported", 0
sv10_addSourceBuf:   db "addSourceBuffer", 0
sv10_endOfStream:    db "endOfStream", 0
sv10_appendBuffer:   db "appendBuffer", 0
sv10_readyState:     db "readyState", 0
sv10_sourceBuffers:  db "sourceBuffers", 0
sv10_sourceopen:     db "sourceopen", 0
sv10_updateend:      db "updateend", 0
sv10_updating:       db "updating", 0
sv10_buffered:       db "buffered", 0
sv10_blob_pfx:       db "blob:assemblium/", 0
sv10_createObjURL:   db "createObjectURL", 0
sv10_revokeObjURL:   db "revokeObjectURL", 0
sv10_createPolicy:   db "createPolicy", 0
sv10_createHTML:     db "createHTML", 0
sv10_createScript:   db "createScript", 0
sv10_createScrURL:   db "createScriptURL", 0
sv10_isHTML:         db "isHTML", 0
sv10_isScript:       db "isScript", 0
sv10_isScriptURL:    db "isScriptURL", 0
sv10_emptyHTML:      db "emptyHTML", 0
sv10_emptyScript:    db "emptyScript", 0
sv10_defaultPolicy:  db "defaultPolicy", 0
sv10_observe:        db "observe", 0
sv10_unobserve:      db "unobserve", 0
sv10_disconnect:     db "disconnect", 0
sv10_takeRecords:    db "takeRecords", 0
sv10_contentRect:    db "contentRect", 0
sv10_interRect:      db "intersectionRect", 0
sv10_boundRect:      db "boundingClientRect", 0
sv10_isIntersect:    db "isIntersecting", 0
sv10_interRatio:     db "intersectionRatio", 0
sv10_width:          db "width", 0
sv10_height:         db "height", 0
sv10_top:            db "top", 0
sv10_left:           db "left", 0
sv10_right:          db "right", 0
sv10_bottom:         db "bottom", 0
sv10_encoding:       db "encoding", 0
sv10_utf8:           db "utf-8", 0
sv10_mode:           db "mode", 0
sv10_src:            db "src", 0
sv10_any:            db "any", 0
sv10_fulfilled:      db "fulfilled", 0
sv10_rejected:       db "rejected", 0
sv10_reason:         db "reason", 0
sv10_connectedCb:    db "connectedCallback", 0
sv10_disconnCb:      db "disconnectedCallback", 0
sv10_attrChgCb:      db "attributeChangedCallback", 0
sv10_obsAttrs:       db "observedAttributes", 0
sv10_ce_up:          db "__ce_up", 0
sv10_mse_id:         db "__mse_id", 0
sv10_is_audio:       db "__isaud", 0
sv10_rules:          db "__rules", 0
sv10_cb:             db "__cb", 0
sv10_tg:             db "__tg", 0
sv10_et:             db "__et", 0
sv10_audio_pfx:      db "audio/", 0
sv10_onsourceopen:   db "onsourceopen", 0
sv10_onupdateend:    db "onupdateend", 0
sv10_onabort:        db "onabort", 0
sv10_proto_key:      db "__proto__", 0
sv10_ended:          db "ended", 0

section .bss
g_dom_ser_buf:      resb 65536
alignb 16
g_ce_count:         resd 1
g_img_load_depth:   resd 1
g_mse_hobjs:        resd 16
g_ce_table:         resb CE_MAX_DEFS * CE_ENTRY_SIZE
g_wgpu_canvas_id:   resd 1
g_wgpu_ubuf_id:     resd 1
g_wgpu_sbuf_id:     resd 1
g_wgpu_cmd_next:    resd 1
g_wgpu_cmds:        resb 16 * WGCMD_SIZE
g_session_storage:  resb SS_MAX_ENTRIES * SS_ENTRY_SIZE
g_loc_href:         resb 1024
g_loc_href_len:     resd 1
g_hist_len:         resd 1
g_hist_state_str:   resb 512
g_hist_state_len:   resd 1
g_prng_state:       resq 1
g_proto_prom:       resd 1
g_proto_map:        resd 1
g_proto_set:        resd 1
g_proto_regexp:     resd 1
g_proto_date:       resd 1
g_proto_tw:         resd 1
g_doc_impl_hobj:    resd 1
g_proto_et:         resd 1
g_proto_node_base:  resd 1
g_proto_gen:        resd 1
g_proto_elem:       resd 1
g_proto_doc:        resd 1
g_proto_docfrag:    resd 1
g_proto_shadow:     resd 1
g_math_hobj:        resd 1
g_json_hobj:        resd 1
g_loc_synced:       resd 1
g_rtc_peer_count:   resd 1
g_rtc_peer_hobjs:   resd 8
g_rtc_polling:      resd 1
g_es_throw_trace_cnt: resd 1

section .text

global es_init_vm
global es_lookup_builtin
global es_exec_ctor
global es_exec_ns_method
global es_exec_hobj_ext
global es_exec_arr_ext
global es_exec_str_ext
global es_exec_num_method
global es_exec_fn_method
global es_call_native_fn
global es_get_obj_prop
global es_dom_get_prop
global es_dom_set_prop
global es_dom_method
global es_doc_get_prop
global es_doc_method
global es_dispatch_event
global es_add_ev_listener
global es_remove_ev_listener
global es_style_method
global es_dataset_get
global es_dataset_set
global es_symbol_desc
global es_qsa_split
global g_proto_prom
global g_proto_map, g_proto_set, g_proto_regexp
global g_proto_node_base, g_proto_docfrag, g_proto_shadow, g_proto_gen
global g_math_hobj, g_json_hobj
global es_throw_err, es_nfn_length
global es_rtc_poll_all
global g_rtc_peer_count
global es_webgpu_make_ctx
global es_ce_on_connect, es_ce_on_disconnect, es_ce_on_attr, es_ce_upgrade_if_defined, es_mse_on_video_src
global es_template_get_frag, es_dom_insert_before

; ============================================================================
; es_init_vm(rdi=vm)
; Initializes global window HOBJ, core prototypes with JVT_NATIVE_FN methods,
; well-known Symbols, location URL, and history state.
; ============================================================================
es_init_vm:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 32                 ; JsVal tmp
    mov rbx, rdi

    ; Reset WebGPU JS host binding state + Custom Elements + MSE table
    mov dword [rel g_wgpu_canvas_id], -1
    mov dword [rel g_wgpu_ubuf_id], -1
    mov dword [rel g_wgpu_sbuf_id], -1
    mov dword [rel g_wgpu_cmd_next], 0
    mov dword [rel g_ce_count], 0
    mov dword [rel g_es_throw_trace_cnt], 0
    lea rdi, [rel g_mse_hobjs]
    mov eax, -1
    mov ecx, 16
    cld
    rep stosd

    ; Seed PRNG if 0
    cmp qword [rel g_prng_state], 0
    jne .rng_ok
    call sys_now_us
    mov rcx, 0x9E3779B97F4A7C15
    xor rax, rcx
    mov [rel g_prng_state], rax
.rng_ok:

    ; Initialize 4 well-known Symbols (IDs 1..4)
    mov dword [rbx + VM_SYM_COUNT], 7
    lea r12, [rbx + VM_SYMS_OFF]
    lea rax, [rel s_sym_iter_d]
    mov [r12 + 0*SYM_SIZE + SYM_DESC_PTR], rax
    mov qword [r12 + 0*SYM_SIZE + SYM_DESC_LEN], 15
    lea rax, [rel s_sym_tag_d]
    mov [r12 + 1*SYM_SIZE + SYM_DESC_PTR], rax
    mov qword [r12 + 1*SYM_SIZE + SYM_DESC_LEN], 18
    lea rax, [rel s_sym_inst_d]
    mov [r12 + 2*SYM_SIZE + SYM_DESC_PTR], rax
    mov qword [r12 + 2*SYM_SIZE + SYM_DESC_LEN], 18
    lea rax, [rel s_sym_prim_d]
    mov [r12 + 3*SYM_SIZE + SYM_DESC_PTR], rax
    mov qword [r12 + 3*SYM_SIZE + SYM_DESC_LEN], 18
    lea rax, [rel s_sym_disp_d]
    mov [r12 + 4*SYM_SIZE + SYM_DESC_PTR], rax
    mov qword [r12 + 4*SYM_SIZE + SYM_DESC_LEN], 14
    lea rax, [rel s_sym_aiter_d]
    mov [r12 + 5*SYM_SIZE + SYM_DESC_PTR], rax
    mov qword [r12 + 5*SYM_SIZE + SYM_DESC_LEN], 20
    lea rax, [rel s_sym_spec_d]
    mov [r12 + 6*SYM_SIZE + SYM_DESC_PTR], rax
    mov qword [r12 + 6*SYM_SIZE + SYM_DESC_LEN], 14

    ; Allocate real global window HOBJ & document expando HOBJ
    mov rdi, rbx
    call vm_hobj_new
    mov [rbx + VM_WINDOW_OBJ], eax
    mov r12d, eax
    ; window.top / parent / self / frames / globalThis / window === window
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r12
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel sv10_top]
    mov ecx, 3
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_win_parent]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_win_self]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_win_frames]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    call vm_hobj_new
    mov [rbx + VM_DOC_OBJ], eax

    ; Allocate core prototypes
    mov rdi, rbx
    call vm_hobj_new
    mov [rbx + VM_PROTO_OBJ], eax
    mov r12d, eax

    ; Populate Object.prototype
    %macro SET_NFN 4
        mov dword [rsp + VAL_TYPE], JVT_NATIVE_FN
        mov dword [rsp + VAL_EXTRA], 0
        mov qword [rsp + VAL_DATA], %4
        mov qword [rsp + VAL_LEN], 0
        mov rdi, rbx
        mov esi, %1
        lea rdx, [rel %2]
        mov ecx, %3
        mov r8, rsp
        call vm_hobj_set
    %endmacro

    SET_NFN r12d, s_hasOwnProperty, 14, NFN_OBJ_HASOWN
    SET_NFN r12d, s_toString,       8,  NFN_OBJ_TOSTRING
    SET_NFN r12d, s_valueOf,        7,  NFN_OBJ_VALUEOF
    mov dword [rsp + VAL_TYPE], JVT_OBJ
    mov dword [rsp + VAL_EXTRA], 0
    mov qword [rsp + VAL_DATA], OBJ_OBJECT_NS
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_constructor]
    mov ecx, 11
    mov r8, rsp
    call vm_hobj_set

    ; Array.prototype
    mov rdi, rbx
    call vm_hobj_new
    mov [rbx + VM_PROTO_ARR], eax
    mov r12d, eax
    SET_NFN r12d, s_slice,    5, NFN_ARR_SLICE
    SET_NFN r12d, s_push,     4, NFN_ARR_PUSH
    SET_NFN r12d, s_pop,      3, NFN_ARR_POP
    SET_NFN r12d, s_shift,    5, NFN_ARR_SHIFT
    SET_NFN r12d, s_unshift,  7, NFN_ARR_UNSHIFT
    SET_NFN r12d, s_splice,   6, NFN_ARR_SPLICE
    SET_NFN r12d, s_concat,   6, NFN_ARR_CONCAT
    SET_NFN r12d, s_join,     4, NFN_ARR_JOIN
    SET_NFN r12d, s_indexOf,  7, NFN_ARR_INDEXOF
    SET_NFN r12d, s_map,      3, NFN_ARR_MAP
    SET_NFN r12d, s_filter,   6, NFN_ARR_FILTER
    SET_NFN r12d, s_forEach,  7, NFN_ARR_FOREACH
    SET_NFN r12d, s_reduce,   6, NFN_ARR_REDUCE
    SET_NFN r12d, s_some,     4, NFN_ARR_SOME
    SET_NFN r12d, s_every,    5, NFN_ARR_EVERY
    SET_NFN r12d, s_find,     4, NFN_ARR_FIND
    mov dword [rsp + VAL_TYPE], JVT_OBJ
    mov dword [rsp + VAL_EXTRA], 0
    mov qword [rsp + VAL_DATA], OBJ_ARRAY_NS
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_constructor]
    mov ecx, 11
    mov r8, rsp
    call vm_hobj_set

    ; String.prototype
    mov rdi, rbx
    call vm_hobj_new
    mov [rbx + VM_PROTO_STR], eax
    mov r12d, eax
    SET_NFN r12d, s_slice,    5, NFN_STR_SLICE
    SET_NFN r12d, s_split,    5, NFN_STR_SPLIT
    SET_NFN r12d, s_replace,  7, NFN_STR_REPLACE
    SET_NFN r12d, s_indexOf,  7, NFN_STR_INDEXOF
    SET_NFN r12d, s_trim,     4, NFN_STR_TRIM

    ; Function.prototype
    mov rdi, rbx
    call vm_hobj_new
    mov [rbx + VM_PROTO_FN], eax
    mov r12d, eax
    SET_NFN r12d, s_call,     4, NFN_FN_CALL
    SET_NFN r12d, s_apply,    5, NFN_FN_APPLY
    SET_NFN r12d, s_bind,     4, NFN_FN_BIND
    SET_NFN r12d, s_toString, 8, NFN_FN_TOSTRING

    ; Number.prototype, Error.prototype, Event.prototype, Node.prototype
    mov rdi, rbx
    call vm_hobj_new
    mov [rbx + VM_PROTO_NUM], eax
    mov rdi, rbx
    call vm_hobj_new
    mov [rbx + VM_PROTO_ERR], eax
    mov r12d, eax
    SET_NFN r12d, s_toString, 8, NFN_ERR_TOSTRING
    mov rdi, rbx
    call vm_hobj_new
    mov [rbx + VM_PROTO_EVT], eax
    mov r12d, eax
    SET_NFN r12d, s_composedPath, 12, NFN_EV_COMPOSED_PATH

    ; ES6 Generator.prototype ({ next, throw, return, [Symbol.iterator] })
    mov rdi, rbx
    call vm_hobj_new
    mov [rel g_proto_gen], eax
    mov r12d, eax
    SET_NFN r12d, s_next,          4, NFN_GEN_NEXT
    SET_NFN r12d, s_throw_m,       5, NFN_GEN_THROW
    SET_NFN r12d, s_return_m,      6, NFN_GEN_RETURN
    SET_NFN r12d, s_sym_iter_key, 23, NFN_GEN_ITER

    ; EventTarget -> Node -> Element -> HTMLElement (VM_PROTO_NODE) + Document / DocumentFragment / ShadowRoot
    mov rdi, rbx
    call vm_hobj_new
    mov [rel g_proto_et], eax
    mov r12d, eax
    SET_NFN r12d, s_addEventListener, 16, NFN_DOM_ADD_EV
    SET_NFN r12d, s_removeEvLst,      19, NFN_DOM_REM_EV
    SET_NFN r12d, s_dispatchEvent,    13, NFN_DOM_DISP_EV

    mov rdi, rbx
    call vm_hobj_new
    mov [rel g_proto_node_base], eax
    mov r12d, eax
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rel g_proto_et]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
%macro SET_DOM_ACC 5
    mov dword [rsp + VAL_TYPE], JVT_ACCESSOR
    mov dword [rsp + VAL_DATA], (%4)
    mov dword [rsp + VAL_DATA + 4], (%5)
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, %1
    lea rdx, [rel %2]
    mov ecx, %3
    mov r8, rsp
    call vm_hobj_define
%endmacro

    SET_NFN r12d, s_appendChild,      11, NFN_DOM_APPEND
    SET_NFN r12d, s_removeChild,      11, NFN_DOM_REMOVE_CH
    SET_NFN r12d, s_insertBefore,     12, NFN_DOM_INSERT_BEF
    SET_NFN r12d, s_replaceChild,     12, NFN_DOM_REPLACE_CH
    SET_NFN r12d, s_cloneNode,        9,  NFN_DOM_CLONE
    SET_NFN r12d, s_contains,         8,  NFN_DOM_CONTAINS
    SET_NFN r12d, s_getRootNode,      11, NFN_DOM_GET_ROOT
    SET_DOM_ACC r12d, s_parentNode,     10, ACC_NATIVE_BIT | 200, -1
    SET_DOM_ACC r12d, s_parentElement,  13, ACC_NATIVE_BIT | 201, -1
    SET_DOM_ACC r12d, s_firstChild,     10, ACC_NATIVE_BIT | 202, -1
    SET_DOM_ACC r12d, s_lastChild,       9, ACC_NATIVE_BIT | 203, -1
    SET_DOM_ACC r12d, s_nextSibling,    11, ACC_NATIVE_BIT | 204, -1
    SET_DOM_ACC r12d, s_prevSibling,    15, ACC_NATIVE_BIT | 205, -1
    SET_DOM_ACC r12d, s_childNodes,     10, ACC_NATIVE_BIT | 206, -1
    SET_DOM_ACC r12d, s_dp_textContent, 11, ACC_NATIVE_BIT | 207, ACC_NATIVE_BIT | 230
    SET_DOM_ACC r12d, s_nodeValue,       9, ACC_NATIVE_BIT | 208, ACC_NATIVE_BIT | 231
    SET_DOM_ACC r12d, s_nodeType,        8, ACC_NATIVE_BIT | 209, -1
    SET_DOM_ACC r12d, s_nodeName,        8, ACC_NATIVE_BIT | 210, -1
    SET_DOM_ACC r12d, s_ownerDocument,  13, ACC_NATIVE_BIT | 211, -1
    SET_DOM_ACC r12d, s_isConnected,    11, ACC_NATIVE_BIT | 212, -1

    mov rdi, rbx
    call vm_hobj_new
    mov [rel g_proto_elem], eax
    mov r12d, eax
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rel g_proto_node_base]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    SET_NFN r12d, s_hasAttribute,     12, NFN_DOM_HAS_ATTR
    SET_NFN r12d, s_hasAttributes,    13, NFN_DOM_HAS_ATTRS
    SET_NFN r12d, s_getAttribute,     12, NFN_DOM_GET_ATTR
    SET_NFN r12d, s_setAttribute,     12, NFN_DOM_SET_ATTR
    SET_NFN r12d, s_removeAttribute,  15, NFN_DOM_REM_ATTR
    SET_NFN r12d, s_querySelector,    13, NFN_DOM_QS
    SET_NFN r12d, s_querySelectorAll, 16, NFN_DOM_QSA
    SET_NFN r12d, s_closest,          7,  NFN_DOM_CLOSEST
    SET_NFN r12d, s_matches,          7,  NFN_DOM_MATCHES
    SET_NFN r12d, s_getBCR,           21, NFN_DOM_GBCR
    SET_NFN r12d, s_remove,           6,  NFN_DOM_REMOVE
    SET_NFN r12d, s_attachShadow_es,  12, NFN_DOM_ATTACH_SH
    SET_DOM_ACC r12d, s_firstElChild,   17, ACC_NATIVE_BIT | 213, -1
    SET_DOM_ACC r12d, s_lastElChild,    16, ACC_NATIVE_BIT | 214, -1
    SET_DOM_ACC r12d, s_nextElSib,      18, ACC_NATIVE_BIT | 215, -1
    SET_DOM_ACC r12d, s_prevElSib,      22, ACC_NATIVE_BIT | 216, -1
    SET_DOM_ACC r12d, s_children,        8, ACC_NATIVE_BIT | 217, -1
    SET_DOM_ACC r12d, s_dp_childElCnt,  17, ACC_NATIVE_BIT | 218, -1
    SET_DOM_ACC r12d, s_dp_innerHTML,    9, ACC_NATIVE_BIT | 219, ACC_NATIVE_BIT | 232
    SET_DOM_ACC r12d, s_outerHTML,       9, ACC_NATIVE_BIT | 220, -1
    SET_DOM_ACC r12d, s_dp_id,           2, ACC_NATIVE_BIT | 221, ACC_NATIVE_BIT | 233
    SET_DOM_ACC r12d, s_dp_className,    9, ACC_NATIVE_BIT | 222, ACC_NATIVE_BIT | 234
    SET_DOM_ACC r12d, s_dp_slot,         4, ACC_NATIVE_BIT | 223, ACC_NATIVE_BIT | 235

    mov rdi, rbx
    call vm_hobj_new
    mov [rbx + VM_PROTO_NODE], eax
    mov r12d, eax
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rel g_proto_elem]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set

    ; Document.prototype -> Node.prototype
    mov rdi, rbx
    call vm_hobj_new
    mov [rel g_proto_doc], eax
    mov r12d, eax
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rel g_proto_node_base]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    SET_NFN r12d, s_querySelector,    13, NFN_DOM_QS
    SET_NFN r12d, s_querySelectorAll, 16, NFN_DOM_QSA
    SET_DOM_ACC r12d, s_firstElChild,   17, ACC_NATIVE_BIT | 213, -1
    SET_DOM_ACC r12d, s_lastElChild,    16, ACC_NATIVE_BIT | 214, -1
    SET_DOM_ACC r12d, s_children,        8, ACC_NATIVE_BIT | 217, -1
    SET_DOM_ACC r12d, s_dp_childElCnt,  17, ACC_NATIVE_BIT | 218, -1

    ; DocumentFragment.prototype -> Node.prototype
    mov rdi, rbx
    call vm_hobj_new
    mov [rel g_proto_docfrag], eax
    mov r12d, eax
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rel g_proto_node_base]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    SET_DOM_ACC r12d, s_firstElChild,   17, ACC_NATIVE_BIT | 213, -1
    SET_DOM_ACC r12d, s_lastElChild,    16, ACC_NATIVE_BIT | 214, -1
    SET_DOM_ACC r12d, s_children,        8, ACC_NATIVE_BIT | 217, -1
    SET_DOM_ACC r12d, s_dp_childElCnt,  17, ACC_NATIVE_BIT | 218, -1
    SET_NFN r12d, s_querySelector,    13, NFN_DOM_QS
    SET_NFN r12d, s_querySelectorAll, 16, NFN_DOM_QSA

    ; ShadowRoot.prototype -> DocumentFragment.prototype
    mov rdi, rbx
    call vm_hobj_new
    mov [rel g_proto_shadow], eax
    mov r12d, eax
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rel g_proto_docfrag]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set

    ; Promise.prototype (needed by Preact/React microtask schedulers: Promise.prototype.then.bind(...))
    mov rdi, rbx
    call vm_hobj_new
    mov [rel g_proto_prom], eax
    mov r12d, eax
    SET_NFN r12d, s_then,     4, NFN_PROM_THEN
    SET_NFN r12d, s_catch,    5, NFN_PROM_CATCH
    SET_NFN r12d, s_finally,  7, NFN_PROM_FINALLY

    ; Map.prototype
    mov rdi, rbx
    call vm_hobj_new
    mov [rel g_proto_map], eax
    mov r12d, eax
    SET_NFN r12d, s_get,      3, NFN_MAP_GET
    SET_NFN r12d, s_set,      3, NFN_MAP_SET
    SET_NFN r12d, s_has,      3, NFN_MAP_HAS
    SET_NFN r12d, s_delete,   6, NFN_MAP_DELETE
    SET_NFN r12d, s_clear,    5, NFN_MAP_CLEAR

    ; Set.prototype
    mov rdi, rbx
    call vm_hobj_new
    mov [rel g_proto_set], eax
    mov r12d, eax
    SET_NFN r12d, s_add,      3, NFN_SET_ADD
    SET_NFN r12d, s_has,      3, NFN_SET_HAS
    SET_NFN r12d, s_delete,   6, NFN_SET_DELETE
    SET_NFN r12d, s_clear,    5, NFN_SET_CLEAR

    ; RegExp.prototype
    mov rdi, rbx
    call vm_hobj_new
    mov [rel g_proto_regexp], eax
    mov r12d, eax
    SET_NFN r12d, s_exec,     4, NFN_REGEXP_EXEC
    SET_NFN r12d, s_test,     4, NFN_REGEXP_TEST

    ; Date.prototype (table-driven compact install)
    mov rdi, rbx
    call vm_hobj_new
    mov [rel g_proto_date], eax
    mov r12d, eax
    lea r13, [rel s_dt_tbl]
.dt_init_l:
    movzx r8d, byte [r13]
    test r8d, r8d
    jz .dt_init_done
    movzx ecx, byte [r13 + 1]
    lea rdx, [r13 + 2]
    push rcx
    mov rdi, rbx
    mov esi, r12d
    call es_set_nfn_prop
    pop rcx
    lea r13, [r13 + rcx + 2]
    jmp .dt_init_l
.dt_init_done:

    ; TreeWalker.prototype (W3C DOM Level 2 Traversal — used by Shadow DOM & template stamping)
    mov rdi, rbx
    call vm_hobj_new
    mov [rel g_proto_tw], eax
    mov r12d, eax
    SET_NFN r12d, s_parentNode,      10, NFN_TW_PARENT
    SET_NFN r12d, s_firstChild,      10, NFN_TW_FIRST
    SET_NFN r12d, s_lastChild,       9,  NFN_TW_LAST
    SET_NFN r12d, s_nextSibling,     11, NFN_TW_NEXTSIB
    SET_NFN r12d, s_previousSibling, 15, NFN_TW_PREVSIB
    SET_NFN r12d, s_nextNode,        8,  NFN_TW_NEXTNODE
    SET_NFN r12d, s_previousNode,    12, NFN_TW_PREVNODE

    ; document.implementation HOBJ
    mov rdi, rbx
    call vm_hobj_new
    mov [rel g_doc_impl_hobj], eax
    mov r12d, eax
    SET_NFN r12d, s_createHTMLDoc,   18, NFN_IMPL_HTMLDOC

    ; window.NodeFilter constants object
    mov rdi, rbx
    call vm_hobj_new
    mov r12d, eax
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov qword [rsp + VAL_LEN], 0
    mov rax, 0xFFFFFFFF
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_SHOW_ALL]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_set
    mov qword [rsp + VAL_DATA], 1
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_SHOW_ELEMENT]
    mov ecx, 12
    mov r8, rsp
    call vm_hobj_set
    mov qword [rsp + VAL_DATA], 4
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_SHOW_TEXT]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    mov qword [rsp + VAL_DATA], 128
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_SHOW_COMMENT]
    mov ecx, 12
    mov r8, rsp
    call vm_hobj_set
    mov qword [rsp + VAL_DATA], 1
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_FILTER_ACCEPT]
    mov ecx, 13
    mov r8, rsp
    call vm_hobj_set
    mov qword [rsp + VAL_DATA], 2
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_FILTER_REJECT]
    mov ecx, 13
    mov r8, rsp
    call vm_hobj_set
    mov qword [rsp + VAL_DATA], 3
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_FILTER_SKIP]
    mov ecx, 11
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r12
    mov rdi, rbx
    mov esi, [rbx + VM_WINDOW_OBJ]
    lea rdx, [rel s_NodeFilter]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_set

    ; Backing expando HOBJs for Math & JSON namespaces
    mov rdi, rbx
    call vm_hobj_new
    mov [rel g_math_hobj], eax
    mov rdi, rbx
    call vm_hobj_new
    mov [rel g_json_hobj], eax

    ; Initialize location.href from DOC_BASE_URL_PTR (Url* struct) or default http://localhost/
    mov dword [rel g_rtc_peer_count], 0
    mov dword [rel g_rtc_polling], 0
    mov dword [rel g_hist_len], 1
    mov dword [rel g_hist_state_len], 0
    mov dword [rel g_loc_synced], 0
    mov rax, [rbx + VM_DOC]
    mov rdi, [rax + DOC_BASE_URL_PTR]
    test rdi, rdi
    jz .def_url
    lea rsi, [rel s_empty]
    xor edx, edx
    lea rcx, [rel g_loc_href]
    mov r8d, 1020
    call url_resolve
    test rax, rax
    jle .def_url
    mov dword [rel g_loc_synced], 1
    jmp .ul_done
.def_url:
    lea rdi, [rel g_loc_href]
    lea rsi, [rel s_localhost_def]
    mov edx, 17
    call mem_copy
    mov eax, 17
.ul_done:
    mov [rel g_loc_href_len], eax
    lea rcx, [rel g_loc_href]
    mov byte [rcx + rax], 0

    ; Register standard WebIDL DOM & Event interface constructors (each with real .prototype HOBJ)
    lea r12, [rel s_webidl_ctors]
.widl_loop:
    cmp byte [r12], 0
    je .widl_done
    mov rdi, r12
    call str_len
    mov r13, rax
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .widl_done
    push rax                    ; cls_id
    imul rcx, rax, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_CLASS
    mov rdi, rbx
    call vm_hobj_new            ; proto_id
    test eax, eax
    js .widl_pop_done
    ; proto.__proto__ = VM_PROTO_NODE (or VM_PROTO_EVT for *Event)
    mov dword [rsp + 8 + VAL_TYPE], JVT_HOBJ
    mov ecx, [rbx + VM_PROTO_NODE]
    mov [rsp + 8 + VAL_DATA], rcx
    mov qword [rsp + 8 + VAL_LEN], 0
    push rax
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    lea r8, [rsp + 16]
    call vm_hobj_set
    pop rax
    ; cls.prototype = proto
    mov dword [rsp + 8 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 8 + VAL_DATA], rax
    mov qword [rsp + 8 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp]
    lea rdx, [rel s_prototype]
    mov ecx, 9
    lea r8, [rsp + 8]
    call vm_hobj_set
    pop rax                     ; cls_id
    ; window[Name] = cls
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rbx + VM_WINDOW_OBJ]
    mov rdx, r12
    mov rcx, r13
    mov r8, rsp
    call vm_hobj_set
    lea r12, [r12 + r13 + 1]
    jmp .widl_loop
.widl_pop_done:
    pop rax
.widl_done:

    ; Install Array.prototype[Symbol.iterator] & String.prototype[Symbol.iterator]
    mov rdi, rbx
    mov esi, [rbx + VM_PROTO_ARR]
    lea rdx, [rel s_sym_iter_key]
    mov ecx, 23
    mov r8d, NFN_ARR_ITER
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, [rbx + VM_PROTO_STR]
    lea rdx, [rel s_sym_iter_key]
    mov ecx, 23
    mov r8d, NFN_ARR_ITER
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, [rel g_proto_map]
    lea rdx, [rel s_sym_iter_key]
    mov ecx, 23
    mov r8d, NFN_ARR_ITER
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, [rel g_proto_set]
    lea rdx, [rel s_sym_iter_key]
    mov ecx, 23
    mov r8d, NFN_ARR_ITER
    call es_set_nfn_prop

    ; Default top-level 'this' = window HOBJ (so UMD `(this, function...)` binds globals!)
    mov dword [rbx + VM_THIS_VAL + VAL_TYPE], JVT_HOBJ
    mov dword [rbx + VM_THIS_VAL + VAL_EXTRA], 0
    mov eax, [rbx + VM_WINDOW_OBJ]
    mov [rbx + VM_THIS_VAL + VAL_DATA], rax
    mov qword [rbx + VM_THIS_VAL + VAL_LEN], 0

    add rsp, 32
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; es_symbol_desc(rdi=vm, esi=sym_id, rdx=out_ptr_ptr, rcx=out_len_ptr)
; ============================================================================
es_symbol_desc:
    test esi, esi
    jz .empty
    dec esi
    cmp esi, [rdi + VM_SYM_COUNT]
    jae .empty
    imul rax, rsi, SYM_SIZE
    mov r8, [rdi + VM_SYMS_OFF + rax + SYM_DESC_PTR]
    mov r9, [rdi + VM_SYMS_OFF + rax + SYM_DESC_LEN]
    test r8, r8
    jz .empty
    mov [rdx], r8
    mov [rcx], r9
    ret
.empty:
    lea rax, [rel s_empty]
    mov [rdx], rax
    mov qword [rcx], 0
    ret

; ============================================================================
; es_lookup_builtin(rdi=name_ptr, rsi=name_len) -> eax = OBJ_* or 0
; ============================================================================
es_lookup_builtin:
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi

%macro CHK_ESB 3
    cmp r13, %2
    jne %%n
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel %1]
    mov ecx, %2
    call str_eq
    test eax, eax
    jz %%n
    mov eax, %3
    jmp .ret
%%n:
%endmacro

    CHK_ESB s_self,            4,  OBJ_WINDOW
    CHK_ESB s_globalThis,      10, OBJ_WINDOW
    CHK_ESB s_Symbol,          6,  OBJ_SYMBOL_CTOR
    CHK_ESB s_Proxy,           5,  OBJ_PROXY_CTOR
    CHK_ESB s_Reflect,         7,  OBJ_REFLECT_NS
    CHK_ESB s_WeakMap,         7,  OBJ_WEAKMAP_CTOR
    CHK_ESB s_WeakSet,         7,  OBJ_WEAKSET_CTOR
    CHK_ESB s_BigInt,          6,  OBJ_BIGINT_CTOR
    CHK_ESB s_Error,           5,  OBJ_ERROR_CTOR
    CHK_ESB s_TypeError,       9,  OBJ_TYPEERROR_CTOR
    CHK_ESB s_RangeError,      10, OBJ_RANGEERROR_CTOR
    CHK_ESB s_SyntaxError,     11, OBJ_SYNTAXERR_CTOR
    CHK_ESB s_ReferenceError,  14, OBJ_REFERROR_CTOR
    CHK_ESB s_String,          6,  OBJ_STRING_CTOR
    CHK_ESB s_Number,          6,  OBJ_NUMBER_CTOR
    CHK_ESB s_Boolean,         7,  OBJ_BOOLEAN_CTOR
    CHK_ESB s_Function,        8,  OBJ_FUNCTION_CTOR
    CHK_ESB s_Date,            4,  OBJ_DATE_CTOR
    CHK_ESB s_performance,     11, OBJ_PERF_NS
    CHK_ESB s_MessageChannel,  14, OBJ_MSGCHAN_CTOR
    CHK_ESB s_AbortController, 15, OBJ_ABORTCTRL_CTOR
    CHK_ESB s_Headers,         7,  OBJ_HEADERS_CTOR
    CHK_ESB s_Response,        8,  OBJ_RESPONSE_CTOR
    CHK_ESB s_XMLHttpRequest,  14, OBJ_XHR_CTOR
    CHK_ESB s_Event,           5,  OBJ_EVENT_CTOR
    CHK_ESB s_CustomEvent,     11, OBJ_CUSTOMEV_CTOR
    CHK_ESB s_history,         7,  OBJ_HISTORY_NS
    CHK_ESB s_location,        8,  OBJ_LOCATION_NS
    CHK_ESB s_sessionStorage,  14, OBJ_SESSIONSTORAGE
    CHK_ESB s_navigator,       9,  OBJ_NAVIGATOR_NS
    CHK_ESB s_caches,          6,  OBJ_CACHES_NS
    CHK_ESB s_indexedDB,       9,  OBJ_INDEXEDDB_NS
    CHK_ESB s_RTCPeerConn,     17, OBJ_RTCPC_CTOR
    CHK_ESB s_queueMicrotask,  14, OBJ_QUEUEMT_FN
    CHK_ESB s_setInterval,     11, OBJ_SETINTERVAL_FN
    CHK_ESB s_clearInterval,   13, OBJ_CLEARINTERVAL_F
    CHK_ESB s_clearTimeout,    12, OBJ_CLEARTIMEOUT_FN
    CHK_ESB s_cancelRAF,       20, OBJ_CANCELRAF_FN
    CHK_ESB s_isNaN,           5,  OBJ_ISNAN_FN
    CHK_ESB s_isFinite,        8,  OBJ_ISFINITE_FN
    CHK_ESB s_encURIC,         18, OBJ_ENC_URIC_FN
    CHK_ESB s_decURIC,         18, OBJ_DEC_URIC_FN
    CHK_ESB s_encURI,          9,  OBJ_ENC_URI_FN
    CHK_ESB s_decURI,          9,  OBJ_DEC_URI_FN
    CHK_ESB s_DOMParser,       9,  OBJ_DOMPARSER_CTOR
    CHK_ESB s_Image,           5,  OBJ_IMAGE_CTOR
    CHK_ESB s_Audio,           5,  OBJ_AUDIO_CTOR
    CHK_ESB s_Node,            4,  OBJ_NODE_CTOR
    CHK_ESB s_Element,         7,  OBJ_ELEMENT_CTOR
    CHK_ESB s_HTMLElement,     11, OBJ_HTMLEL_CTOR
    CHK_ESB s_Document,        8,  OBJ_DOCUMENT_CTOR
    CHK_ESB s_Window,          6,  OBJ_WINDOW_CTOR
    CHK_ESB s_TextEncoder,     11, OBJ_TEXTENC_CTOR
    CHK_ESB s_TextDecoder,     11, OBJ_TEXTDEC_CTOR
    CHK_ESB s_DocumentFragment,16, OBJ_DOCFRAG_CTOR
    CHK_ESB s_ShadowRoot,      10, OBJ_SHADOW_CTOR
    CHK_ESB s_URL,              3, OBJ_URL_CTOR
    CHK_ESB s_FormData,         8, OBJ_FORMDATA_CTOR
    CHK_ESB s_chrome,           6, OBJ_CHROME_NS
    CHK_ESB sv10_customElements,14, OBJ_CUSTOMELEMS
    CHK_ESB sv10_MediaSource,   11, OBJ_MEDIASOURCE_CTOR
    CHK_ESB sv10_trustedTypes,  12, OBJ_TRUSTEDTYPES
    CHK_ESB sv10_ResizeObserver,14, OBJ_RESIZEOBS_CTOR
    CHK_ESB sv10_InterObserver, 20, OBJ_INTEROBS_CTOR
    CHK_ESB sv10_structClone,   15, OBJ_STRUCTCLONE_FN
    CHK_ESB sv10_EventTarget,   11, OBJ_EVENTTARGET_CTOR
    CHK_ESB sv10_AbortSignal,   11, OBJ_ABORTSIG_CTOR
    CHK_ESB s_mm_matchMedia,    10, OBJ_MATCHMEDIA_FN

    xor eax, eax
.ret:
    pop r13
    pop r12
    ret

; ============================================================================
; es_get_obj_prop(rdi=vm, rsi=pf_obj, rdx=name_ptr, rcx=name_len, r8=out_val) -> eax=1/0
; Handles .prototype on built-in ctors, Symbol.*, location.*, history.*,
; navigator.*, Number.*, Math.*, dataset.*, sessionStorage.length
; ============================================================================
es_get_obj_prop:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi                ; pf_obj (JsVal*)
    mov r13, rdx                ; name_ptr
    mov r14, rcx                ; name_len
    mov r15, r8                 ; out_val

    mov rax, [r12 + VAL_DATA]

    ; Check ".prototype" on built-in constructors
    cmp r14, 9
    jne .not_proto
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_prototype]
    mov ecx, 9
    push rax
    call str_eq
    pop rcx
    test eax, eax
    mov rax, rcx
    jz .not_proto

    cmp rax, OBJ_OBJECT_NS
    je .gp_obj
    cmp rax, OBJ_ARRAY_NS
    je .gp_arr
    cmp rax, OBJ_STRING_CTOR
    je .gp_str
    cmp rax, OBJ_FUNCTION_CTOR
    je .gp_fn
    cmp rax, OBJ_NUMBER_CTOR
    je .gp_num
    cmp rax, OBJ_ERROR_CTOR
    je .gp_err
    cmp rax, OBJ_TYPEERROR_CTOR
    je .gp_err
    cmp rax, OBJ_RANGEERROR_CTOR
    je .gp_err
    cmp rax, OBJ_SYNTAXERR_CTOR
    je .gp_err
    cmp rax, OBJ_REFERROR_CTOR
    je .gp_err
    cmp rax, OBJ_EVENT_CTOR
    je .gp_evt
    cmp rax, OBJ_EVENTTARGET_CTOR
    je .gp_et
    cmp rax, OBJ_NODE_CTOR
    je .gp_node_base
    cmp rax, OBJ_ELEMENT_CTOR
    je .gp_elem
    cmp rax, OBJ_HTMLEL_CTOR
    je .gp_node
    cmp rax, OBJ_DOCUMENT_CTOR
    je .gp_doc
    cmp rax, OBJ_DOCFRAG_CTOR
    je .gp_docfrag
    cmp rax, OBJ_SHADOW_CTOR
    je .gp_shadow
    cmp rax, OBJ_WINDOW_CTOR
    je .gp_obj
    cmp rax, OBJ_XHR_CTOR
    je .gp_obj
    cmp rax, OBJ_PROMISE_CTOR
    je .gp_prom
    cmp rax, OBJ_MAP_CTOR
    je .gp_map
    cmp rax, OBJ_SET_CTOR
    je .gp_set
    cmp rax, OBJ_REGEXP_CTOR
    je .gp_regexp
    cmp rax, OBJ_DATE_CTOR
    je .gp_date
    ; Generic WebIDL / built-in constructor .prototype (lazy per-ctor HOBJ cached on expando!)
    cmp rax, 128
    jae .not_proto
    mov rdi, rbx
    mov esi, eax
    call vm_get_builtin_expando
    test eax, eax
    js .not_proto
    mov [rsp + 24], eax         ; exp_id
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_prototype]
    mov ecx, 9
    mov r8, r15
    call vm_hobj_get_raw
    test eax, eax
    jnz .gp_ret_done
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .not_proto
    mov dword [r15 + VAL_TYPE], JVT_HOBJ
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 24]
    lea rdx, [rel s_prototype]
    mov ecx, 9
    mov r8, r15
    call vm_hobj_set
.gp_ret_done:
    mov eax, 1
    jmp .ret

.gp_prom: mov eax, [rel g_proto_prom]
          jmp .gp_ret
.gp_map:  mov eax, [rel g_proto_map]
          jmp .gp_ret
.gp_set:  mov eax, [rel g_proto_set]
          jmp .gp_ret
.gp_regexp: mov eax, [rel g_proto_regexp]
          jmp .gp_ret
.gp_date: mov eax, [rel g_proto_date]
          jmp .gp_ret
.gp_obj:  mov eax, [rbx + VM_PROTO_OBJ]
          jmp .gp_ret
.gp_arr:  mov eax, [rbx + VM_PROTO_ARR]
          jmp .gp_ret
.gp_str:  mov eax, [rbx + VM_PROTO_STR]
          jmp .gp_ret
.gp_fn:   mov eax, [rbx + VM_PROTO_FN]
          jmp .gp_ret
.gp_num:  mov eax, [rbx + VM_PROTO_NUM]
          jmp .gp_ret
.gp_err:  mov eax, [rbx + VM_PROTO_ERR]
          jmp .gp_ret
.gp_evt:  mov eax, [rbx + VM_PROTO_EVT]
          jmp .gp_ret
.gp_et:   mov eax, [rel g_proto_et]
          jmp .gp_ret
.gp_node_base: mov eax, [rel g_proto_node_base]
          jmp .gp_ret
.gp_elem: mov eax, [rel g_proto_elem]
          jmp .gp_ret
.gp_doc:  mov eax, [rel g_proto_doc]
          jmp .gp_ret
.gp_docfrag: mov eax, [rel g_proto_docfrag]
          jmp .gp_ret
.gp_shadow: mov eax, [rel g_proto_shadow]
          jmp .gp_ret
.gp_node: mov eax, [rbx + VM_PROTO_NODE]
.gp_ret:
    mov dword [r15 + VAL_TYPE], JVT_HOBJ
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0
    mov eax, 1
    jmp .ret

.not_proto:
    ; Check ".name" on built-in constructors (required by assert.throws & ES spec!)
    cmp r14, 4
    jne .not_name_prop
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_name]
    mov ecx, 4
    push rax
    call str_eq
    pop rcx
    test eax, eax
    mov rax, rcx
    jz .not_name_prop
    cmp rax, OBJ_ERROR_CTOR
    je .gn_err
    cmp rax, OBJ_TYPEERROR_CTOR
    je .gn_terr
    cmp rax, OBJ_RANGEERROR_CTOR
    je .gn_rerr
    cmp rax, OBJ_SYNTAXERR_CTOR
    je .gn_serr
    cmp rax, OBJ_REFERROR_CTOR
    je .gn_referr
    cmp rax, OBJ_OBJECT_NS
    je .gn_obj
    cmp rax, OBJ_ARRAY_NS
    je .gn_arr
    cmp rax, OBJ_STRING_CTOR
    je .gn_str
    cmp rax, OBJ_NUMBER_CTOR
    je .gn_num
    cmp rax, OBJ_BOOLEAN_CTOR
    je .gn_bool
    cmp rax, OBJ_FUNCTION_CTOR
    je .gn_fn
    cmp rax, OBJ_MAP_CTOR
    je .gn_map
    cmp rax, OBJ_SET_CTOR
    je .gn_set
    cmp rax, OBJ_PROMISE_CTOR
    je .gn_prom
    cmp rax, OBJ_SYMBOL_CTOR
    je .gn_sym
    cmp rax, OBJ_REGEXP_CTOR
    je .gn_re
    cmp rax, OBJ_PROXY_CTOR
    je .gn_px
    jmp .not_name_prop
.gn_err:    lea rax, [rel s_Error]
            mov ecx, 5
            jmp .ret_str
.gn_terr:   lea rax, [rel s_TypeError]
            mov ecx, 9
            jmp .ret_str
.gn_rerr:   lea rax, [rel s_RangeError]
            mov ecx, 10
            jmp .ret_str
.gn_serr:   lea rax, [rel s_SyntaxError]
            mov ecx, 11
            jmp .ret_str
.gn_referr: lea rax, [rel s_ReferenceError]
            mov ecx, 14
            jmp .ret_str
.gn_obj:    lea rax, [rel s_Object]
            mov ecx, 6
            jmp .ret_str
.gn_arr:    lea rax, [rel s_Array]
            mov ecx, 5
            jmp .ret_str
.gn_str:    lea rax, [rel s_String]
            mov ecx, 6
            jmp .ret_str
.gn_num:    lea rax, [rel s_Number]
            mov ecx, 6
            jmp .ret_str
.gn_bool:   lea rax, [rel s_Boolean]
            mov ecx, 7
            jmp .ret_str
.gn_fn:     lea rax, [rel s_Function]
            mov ecx, 8
            jmp .ret_str
.gn_map:    lea rax, [rel s_Map]
            mov ecx, 3
            jmp .ret_str
.gn_set:    lea rax, [rel s_Set]
            mov ecx, 3
            jmp .ret_str
.gn_prom:   lea rax, [rel s_Promise]
            mov ecx, 7
            jmp .ret_str
.gn_sym:    lea rax, [rel s_Symbol]
            mov ecx, 6
            jmp .ret_str
.gn_re:     lea rax, [rel s_RegExp]
            mov ecx, 6
            jmp .ret_str
.gn_px:     lea rax, [rel s_Proxy]
            mov ecx, 5
            jmp .ret_str

.not_name_prop:
    cmp rax, OBJ_OBJECT_NS
    je .p_object_ns
    cmp rax, OBJ_ARRAY_NS
    je .p_array_ns
    cmp rax, OBJ_PROMISE_CTOR
    je .p_promise_ns
    cmp rax, OBJ_JSON
    je .p_json_ns
    cmp rax, OBJ_PERF_NS
    je .p_perf_ns
    cmp rax, OBJ_DATE_CTOR
    je .p_date_ns
    cmp rax, OBJ_SYMBOL_CTOR
    je .p_symbol
    cmp rax, OBJ_LOCATION_NS
    je .p_location
    cmp rax, OBJ_HISTORY_NS
    je .p_history
    cmp rax, OBJ_NAVIGATOR_NS
    je .p_navigator
    cmp rax, OBJ_NUMBER_CTOR
    je .p_number
    cmp rax, OBJ_CLASSLIST
    je .p_classlist
    cmp rax, OBJ_MATH
    je .p_math
    cmp rax, OBJ_SESSIONSTORAGE
    je .p_ss
    cmp rax, OBJ_DATASET
    je .p_dataset
    cmp rax, OBJ_NODE_CTOR
    je .p_node_const
    cmp rax, OBJ_NAVIGATOR_GPU
    je .p_nav_gpu
    cmp rax, OBJ_CHROME_NS
    je .p_chrome
    cmp rax, OBJ_CHROME_STORAGE
    je .p_chrome_storage
    cmp rax, OBJ_CHROME_RUNTIME
    je .p_chrome_runtime
    cmp rax, OBJ_TRUSTEDTYPES
    je .p_trustedtypes
    cmp rax, OBJ_BIGINT_CTOR
    je .p_bigint_ns
    xor eax, eax
    jmp .ret

.p_bigint_ns:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_asUintN]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .ret_zero_miss
    mov dword [r15 + VAL_TYPE], JVT_NATIVE_FN
    mov qword [r15 + VAL_DATA], NFN_BIGINT_ASUINT
    mov qword [r15 + VAL_LEN], 0
    mov eax, 1
    jmp .ret

.p_trustedtypes:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel sv10_emptyHTML]
    mov ecx, 9
    call str_eq
    test eax, eax
    jnz .ptt_empty
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel sv10_emptyScript]
    mov ecx, 11
    call str_eq
    test eax, eax
    jnz .ptt_empty
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel sv10_defaultPolicy]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .ret_zero_miss
    mov rdi, r15
    call val_set_js_null
    mov eax, 1
    jmp .ret
.ptt_empty:
    lea rax, [rel s_empty]
    xor ecx, ecx
    jmp .ret_str
.ret_zero_miss:
    xor eax, eax
    jmp .ret

.p_classlist:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_add]
    mov ecx, 3
    call str_eq
    test eax, eax
    jnz .pcl_add
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_remove]
    mov ecx, 6
    call str_eq
    test eax, eax
    jnz .pcl_rem
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_toggle]
    mov ecx, 6
    call str_eq
    test eax, eax
    jnz .pcl_tog
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_contains]
    mov ecx, 8
    call str_eq
    test eax, eax
    jnz .pcl_cont
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_value]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .ret_zero_miss
    mov qword [rsp], 0
    mov qword [rsp + 8], 0
    mov rdi, [rbx + VM_DOC]
    mov esi, [r12 + VAL_EXTRA]
    lea rdx, [rel s_dp_class_attr]
    mov ecx, 5
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    mov rax, [rsp]
    mov rcx, [rsp + 8]
    test rax, rax
    jnz .ret_str
    lea rax, [rel s_empty]
    xor ecx, ecx
    jmp .ret_str
.pcl_add:
    mov eax, NFN_CL_ADD
    jmp .pcl_nfn
.pcl_rem:
    mov eax, NFN_CL_REM
    jmp .pcl_nfn
.pcl_tog:
    mov eax, NFN_CL_TOG
    jmp .pcl_nfn
.pcl_cont:
    mov eax, NFN_CL_CONT
.pcl_nfn:
    mov dword [r15 + VAL_TYPE], JVT_NATIVE_FN
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0
    mov eax, 1
    jmp .ret

.p_object_ns:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_assign]
    mov ecx, 6
    call str_eq
    test eax, eax
    jnz .pon_assign
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_keys]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .pon_keys
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_is]
    mov ecx, 2
    call str_eq
    test eax, eax
    jnz .pon_is
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_create]
    mov ecx, 6
    call str_eq
    test eax, eax
    jnz .pon_create
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_defineProperty]
    mov ecx, 14
    call str_eq
    test eax, eax
    jnz .pon_defprop
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_defineProperties]
    mov ecx, 16
    call str_eq
    test eax, eax
    jz .pon_after_defprops
    mov dword [r15 + VAL_TYPE], JVT_NATIVE_FN
    mov qword [r15 + VAL_DATA], NFN_OBJ_DEFPROPS
    mov qword [r15 + VAL_LEN], 0
    mov eax, 1
    jmp .ret
.pon_after_defprops:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_freeze]
    mov ecx, 6
    call str_eq
    test eax, eax
    jnz .pon_freeze
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_seal]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .pon_seal
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_getPrototypeOf]
    mov ecx, 14
    call str_eq
    test eax, eax
    jnz .pon_getp
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_setPrototypeOf]
    mov ecx, 14
    call str_eq
    test eax, eax
    jz .miss
    mov eax, NFN_OBJ_SETPROTO
    jmp .ret_nfn
.pon_assign:  mov eax, NFN_OBJ_ASSIGN
              jmp .ret_nfn
.pon_keys:    mov eax, NFN_OBJ_KEYS
              jmp .ret_nfn
.pon_is:      mov eax, NFN_OBJ_IS
              jmp .ret_nfn
.pon_create:  mov eax, NFN_OBJ_CREATE
              jmp .ret_nfn
.pon_defprop: mov eax, NFN_OBJ_DEFPROP
              jmp .ret_nfn
.pon_freeze:  mov eax, NFN_OBJ_FREEZE
              jmp .ret_nfn
.pon_seal:    mov eax, NFN_OBJ_SEAL
              jmp .ret_nfn
.pon_getp:    mov eax, NFN_OBJ_GETPROTO
              jmp .ret_nfn

.p_array_ns:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_isArray]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .miss
    mov eax, NFN_ARR_ISARRAY
    jmp .ret_nfn

.p_promise_ns:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_resolve]
    mov ecx, 7
    call str_eq
    test eax, eax
    jnz .ppn_res
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_reject]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .miss
    mov eax, NFN_PROM_REJECT
    jmp .ret_nfn
.ppn_res:
    mov eax, NFN_PROM_RESOLVE
    jmp .ret_nfn

.p_json_ns:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_parse]
    mov ecx, 5
    call str_eq
    test eax, eax
    jnz .pjn_parse
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_stringify]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .miss
    mov eax, NFN_JSON_STRINGIFY
    jmp .ret_nfn
.pjn_parse:
    mov eax, NFN_JSON_PARSE
    jmp .ret_nfn

.p_perf_ns:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_now]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .miss
    mov eax, NFN_PERF_NOW
    jmp .ret_nfn

.p_date_ns:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_now]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .miss
    mov eax, NFN_DATE_NOW
.ret_nfn:
    mov dword [r15 + VAL_TYPE], JVT_NATIVE_FN
    mov dword [r15 + VAL_EXTRA], 0
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0
    mov eax, 1
    jmp .ret

.p_symbol:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_iterator]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .ps_tag
    mov eax, SYM_ITERATOR
    jmp .ps_ret
.ps_tag:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_toStringTag]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .ps_inst
    mov eax, SYM_TOSTRINGTAG
    jmp .ps_ret
.ps_inst:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_hasInstance]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .ps_prim
    mov eax, SYM_HASINSTANCE
    jmp .ps_ret
.ps_prim:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_toPrimitive]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .ps_disp
    mov eax, SYM_TOPRIMITIVE
    jmp .ps_ret
.ps_disp:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_dispose]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .ps_aiter
    mov eax, 5
    jmp .ps_ret
.ps_aiter:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_asyncIterator]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .ps_spec
    mov eax, 6
    jmp .ps_ret
.ps_spec:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_species]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .ps_for
    mov eax, 7
    jmp .ps_ret
.ps_for:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_for]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .ps_keyfor
    mov eax, NFN_SYM_FOR
    jmp .ret_nfn
.ps_keyfor:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_keyFor]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .miss
    mov eax, NFN_SYM_KEYFOR
    jmp .ret_nfn
.ps_ret:
    mov dword [r15 + VAL_TYPE], JVT_SYMBOL
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0
    mov eax, 1
    jmp .ret

.p_location:
    ; Lazily sync g_loc_href from DOC_BASE_URL_PTR (set after js_vm_init!)
    mov rdi, rbx
    call es_sync_loc
    ; href, pathname, search, hash, origin, protocol, host, hostname
    lea r8, [rel g_loc_href]
    mov r9d, [rel g_loc_href_len]
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_href]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .loc_href
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_pathname]
    mov ecx, 8
    call str_eq
    test eax, eax
    jnz .loc_path
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_search]
    mov ecx, 6
    call str_eq
    test eax, eax
    jnz .loc_search
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_hash]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .loc_hash
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_origin]
    mov ecx, 6
    call str_eq
    test eax, eax
    jnz .loc_origin
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_protocol]
    mov ecx, 8
    call str_eq
    test eax, eax
    jnz .loc_proto
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_hostname]
    mov ecx, 8
    call str_eq
    test eax, eax
    jnz .loc_host
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_host]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .loc_host
    jmp .miss

.loc_href:
    mov rdi, rbx
    lea rsi, [rel g_loc_href]
    mov edx, [rel g_loc_href_len]
    call vm_arena_strdup
    mov ecx, [rel g_loc_href_len]
    jmp .ret_str
.loc_proto:
    lea r8, [rel g_loc_href]
    mov r9d, [rel g_loc_href_len]
    xor ecx, ecx
.lp_l:
    cmp ecx, r9d
    jae .lp_def
    cmp byte [r8 + rcx], ':'
    je .lp_f
    inc ecx
    jmp .lp_l
.lp_f:
    inc ecx
    mov rdi, rbx
    mov rsi, r8
    mov rdx, rcx
    push rcx
    call vm_arena_strdup
    pop rcx
    jmp .ret_str
.lp_def:
    lea rax, [rel s_http_proto]
    mov ecx, 5
    jmp .ret_str
.loc_origin:
    lea r8, [rel g_loc_href]
    mov r9d, [rel g_loc_href_len]
    xor ecx, ecx
    ; skip scheme://
.lo_s:
    lea eax, [ecx + 3]
    cmp eax, r9d
    ja .loc_href
    cmp byte [r8 + rcx], ':'
    jne .lo_sn
    cmp byte [r8 + rcx + 1], '/'
    jne .lo_sn
    cmp byte [r8 + rcx + 2], '/'
    je .lo_h
.lo_sn:
    inc ecx
    jmp .lo_s
.lo_h:
    add ecx, 3
.lo_hl:
    cmp ecx, r9d
    jae .lo_done
    mov al, [r8 + rcx]
    cmp al, '/'
    je .lo_done
    cmp al, '?'
    je .lo_done
    cmp al, '#'
    je .lo_done
    inc ecx
    jmp .lo_hl
.lo_done:
    mov rdi, rbx
    mov rsi, r8
    mov rdx, rcx
    push rcx
    call vm_arena_strdup
    pop rcx
    jmp .ret_str
.loc_host:
    lea r8, [rel g_loc_href]
    mov r9d, [rel g_loc_href_len]
    xor ecx, ecx
.lh_s:
    lea eax, [ecx + 3]
    cmp eax, r9d
    ja .ret_empty
    cmp byte [r8 + rcx], ':'
    jne .lh_sn
    cmp byte [r8 + rcx + 1], '/'
    jne .lh_sn
    cmp byte [r8 + rcx + 2], '/'
    je .lh_b
.lh_sn:
    inc ecx
    jmp .lh_s
.lh_b:
    add ecx, 3
    mov edx, ecx
.lh_e:
    cmp ecx, r9d
    jae .lh_d
    mov al, [r8 + rcx]
    cmp al, '/'
    je .lh_d
    cmp al, '?'
    je .lh_d
    cmp al, '#'
    je .lh_d
    inc ecx
    jmp .lh_e
.lh_d:
    sub ecx, edx
    lea rsi, [r8 + rdx]
    mov rdi, rbx
    mov rdx, rcx
    push rcx
    call vm_arena_strdup
    pop rcx
    jmp .ret_str
.loc_path:
    lea r8, [rel g_loc_href]
    mov r9d, [rel g_loc_href_len]
    xor ecx, ecx
.lpa_s:
    lea eax, [ecx + 3]
    cmp eax, r9d
    ja .lpa_sl
    cmp byte [r8 + rcx], ':'
    jne .lpa_sn
    cmp byte [r8 + rcx + 1], '/'
    jne .lpa_sn
    cmp byte [r8 + rcx + 2], '/'
    je .lpa_h
.lpa_sn:
    inc ecx
    jmp .lpa_s
.lpa_h:
    add ecx, 3
.lpa_f:
    cmp ecx, r9d
    jae .lpa_sl
    cmp byte [r8 + rcx], '/'
    je .lpa_b
    inc ecx
    jmp .lpa_f
.lpa_b:
    mov edx, ecx
.lpa_e:
    cmp ecx, r9d
    jae .lpa_d
    mov al, [r8 + rcx]
    cmp al, '?'
    je .lpa_d
    cmp al, '#'
    je .lpa_d
    inc ecx
    jmp .lpa_e
.lpa_d:
    sub ecx, edx
    lea rsi, [r8 + rdx]
    mov rdi, rbx
    mov rdx, rcx
    push rcx
    call vm_arena_strdup
    pop rcx
    jmp .ret_str
.lpa_sl:
    lea rax, [rel s_slash]
    mov ecx, 1
    jmp .ret_str
.loc_search:
    lea r8, [rel g_loc_href]
    mov r9d, [rel g_loc_href_len]
    xor ecx, ecx
.ls_f:
    cmp ecx, r9d
    jae .ret_empty
    cmp byte [r8 + rcx], '?'
    je .ls_b
    cmp byte [r8 + rcx], '#'
    je .ret_empty
    inc ecx
    jmp .ls_f
.ls_b:
    mov edx, ecx
.ls_e:
    cmp ecx, r9d
    jae .ls_d
    cmp byte [r8 + rcx], '#'
    je .ls_d
    inc ecx
    jmp .ls_e
.ls_d:
    sub ecx, edx
    lea rsi, [r8 + rdx]
    mov rdi, rbx
    mov rdx, rcx
    push rcx
    call vm_arena_strdup
    pop rcx
    jmp .ret_str
.loc_hash:
    lea r8, [rel g_loc_href]
    mov r9d, [rel g_loc_href_len]
    xor ecx, ecx
.lha_f:
    cmp ecx, r9d
    jae .ret_empty
    cmp byte [r8 + rcx], '#'
    je .lha_b
    inc ecx
    jmp .lha_f
.lha_b:
    mov ecx, r9d
    sub ecx, eax                ; wait, recompute cleanly
    mov edx, 0
    xor ecx, ecx
.lha_f2:
    cmp ecx, r9d
    jae .ret_empty
    cmp byte [r8 + rcx], '#'
    je .lha_d
    inc ecx
    jmp .lha_f2
.lha_d:
    mov eax, r9d
    sub eax, ecx
    lea rsi, [r8 + rcx]
    mov rdi, rbx
    mov rdx, rax
    push rax
    call vm_arena_strdup
    pop rcx
    jmp .ret_str

.p_history:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_length]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .ph_st
    mov eax, [rel g_hist_len]
    mov dword [r15 + VAL_TYPE], JVT_INT
    mov [r15 + VAL_DATA], rax
    mov eax, 1
    jmp .ret
.ph_st:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_state]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .miss
    mov edx, [rel g_hist_state_len]
    test edx, edx
    jz .ph_null
    mov rdi, rbx
    lea rsi, [rel g_hist_state_str]
    mov rcx, r15
    call json_parse_str
    mov eax, 1
    jmp .ret
.ph_null:
    mov rdi, r15
    call val_set_js_null
    mov eax, 1
    jmp .ret

.p_navigator:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_userAgent]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .pn_lang
    lea rax, [rel s_ua_val]
    mov ecx, 39
    jmp .ret_str
.pn_lang:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_language]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .pn_plat
    lea rax, [rel s_lang_val]
    mov ecx, 5
    jmp .ret_str
.pn_plat:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_platform]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .pn_sw
    lea rax, [rel s_plat_val]
    mov ecx, 12
    jmp .ret_str
.pn_sw:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_serviceWorker]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .pn_gpu
    mov dword [r15 + VAL_TYPE], JVT_OBJ
    mov qword [r15 + VAL_DATA], OBJ_SERVICEWORKER
    mov eax, 1
    jmp .ret
.pn_gpu:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_gpu]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .miss
    mov dword [r15 + VAL_TYPE], JVT_OBJ
    mov qword [r15 + VAL_DATA], OBJ_NAVIGATOR_GPU
    mov eax, 1
    jmp .ret

.p_nav_gpu:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_hasAVX2]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .miss
    call webgpu_has_avx2
    mov dword [r15 + VAL_TYPE], JVT_BOOL
    mov [r15 + VAL_DATA], rax
    mov eax, 1
    jmp .ret

.p_chrome:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_storage_k]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .pch_rt
    mov dword [r15 + VAL_TYPE], JVT_OBJ
    mov qword [r15 + VAL_DATA], OBJ_CHROME_STORAGE
    mov eax, 1
    jmp .ret
.pch_rt:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_runtime_k]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .pch_dnr
    mov dword [r15 + VAL_TYPE], JVT_OBJ
    mov qword [r15 + VAL_DATA], OBJ_CHROME_RUNTIME
    mov eax, 1
    jmp .ret
.pch_dnr:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_dnr_k]
    mov ecx, 21
    call str_eq
    test eax, eax
    jz .miss
    mov dword [r15 + VAL_TYPE], JVT_OBJ
    mov qword [r15 + VAL_DATA], OBJ_CHROME_DNR
    mov eax, 1
    jmp .ret

.p_chrome_storage:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_local_k]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .miss
    mov dword [r15 + VAL_TYPE], JVT_OBJ
    mov qword [r15 + VAL_DATA], OBJ_CHROME_LOCAL
    mov eax, 1
    jmp .ret

.p_chrome_runtime:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_id_key]
    mov ecx, 2
    call str_eq
    test eax, eax
    jz .miss
    lea rax, [rel s_ext_id_val]
    mov ecx, 14
    jmp .ret_str

.p_number:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_MAX_SAFE_INT]
    mov ecx, 16
    call str_eq
    test eax, eax
    jz .pnum_min
    mov dword [r15 + VAL_TYPE], JVT_INT
    mov rax, 9007199254740991
    mov [r15 + VAL_DATA], rax
    mov eax, 1
    jmp .ret
.pnum_min:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_MIN_SAFE_INT]
    mov ecx, 16
    call str_eq
    test eax, eax
    jz .pnum_nan
    mov dword [r15 + VAL_TYPE], JVT_INT
    mov rax, -9007199254740991
    mov [r15 + VAL_DATA], rax
    mov eax, 1
    jmp .ret
.pnum_nan:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_NaN]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .pnum_inf
    mov dword [r15 + VAL_TYPE], JVT_FLOAT
    mov rax, [rel es_f64_nan]
    mov [r15 + VAL_DATA], rax
    mov eax, 1
    jmp .ret
.pnum_inf:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_POS_INF]
    mov ecx, 17
    call str_eq
    test eax, eax
    jz .pnum_ninf
    mov dword [r15 + VAL_TYPE], JVT_FLOAT
    mov rax, [rel es_f64_inf]
    mov [r15 + VAL_DATA], rax
    mov eax, 1
    jmp .ret
.pnum_ninf:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_NEG_INF]
    mov ecx, 17
    call str_eq
    test eax, eax
    jz .pnum_maxv
    mov dword [r15 + VAL_TYPE], JVT_FLOAT
    mov rax, [rel es_f64_neg_inf]
    mov [r15 + VAL_DATA], rax
    mov eax, 1
    jmp .ret
.pnum_maxv:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_MAX_VALUE]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .pnum_minv
    mov dword [r15 + VAL_TYPE], JVT_FLOAT
    mov rax, [rel es_f64_max_val]
    mov [r15 + VAL_DATA], rax
    mov eax, 1
    jmp .ret
.pnum_minv:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_MIN_VALUE]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .pnum_eps
    mov dword [r15 + VAL_TYPE], JVT_FLOAT
    mov rax, [rel es_f64_min_val]
    mov [r15 + VAL_DATA], rax
    mov eax, 1
    jmp .ret
.pnum_eps:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_EPSILON]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .pnum_isfin
    mov dword [r15 + VAL_TYPE], JVT_FLOAT
    mov rax, [rel es_f64_epsilon]
    mov [r15 + VAL_DATA], rax
    mov eax, 1
    jmp .ret
.pnum_isfin:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_isFinite]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .pnum_isnan
    mov eax, NFN_NUM_ISFINITE
    jmp .pnum_nfn
.pnum_isnan:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_isNaN]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .pnum_isint
    mov eax, NFN_NUM_ISNAN
    jmp .pnum_nfn
.pnum_isint:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_isInteger]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .pnum_issafe
    mov eax, NFN_NUM_ISINT
    jmp .pnum_nfn
.pnum_issafe:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_isSafeInteger]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .miss
    mov eax, NFN_NUM_ISSAFEINT
.pnum_nfn:
    mov dword [r15 + VAL_TYPE], JVT_NATIVE_FN
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0
    mov eax, 1
    jmp .ret

.p_math:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_E]
    mov ecx, 1
    call str_eq
    test eax, eax
    jz .pm_ln2
    mov rax, [rel es_f64_e]
    jmp .pm_ret
.pm_ln2:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_LN2]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .pm_s2
    mov rax, [rel es_f64_ln2]
    jmp .pm_ret
.pm_s2:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_SQRT2]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .pm_trunc
    mov rax, [rel es_f64_sqrt2]
.pm_ret:
    mov dword [r15 + VAL_TYPE], JVT_FLOAT
    mov [r15 + VAL_DATA], rax
    mov eax, 1
    jmp .ret
.pm_trunc:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_trunc]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .miss
    mov dword [r15 + VAL_TYPE], JVT_NATIVE_FN
    mov qword [r15 + VAL_DATA], NFN_MATH_TRUNC
    mov qword [r15 + VAL_LEN], 0
    mov eax, 1
    jmp .ret

.p_ss:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_length]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .miss
    xor eax, eax
    xor ecx, ecx
    lea r8, [rel g_session_storage]
.ss_cl:
    cmp ecx, SS_MAX_ENTRIES
    jae .ss_cd
    imul rdx, rcx, SS_ENTRY_SIZE
    cmp dword [r8 + rdx + SS_ACTIVE], 0
    je .ss_cn
    inc eax
.ss_cn:
    inc ecx
    jmp .ss_cl
.ss_cd:
    mov dword [r15 + VAL_TYPE], JVT_INT
    mov [r15 + VAL_DATA], rax
    mov eax, 1
    jmp .ret

.p_dataset:
    mov rdi, rbx
    mov esi, [r12 + VAL_EXTRA]
    mov rdx, r13
    mov rcx, r14
    mov r8, r15
    call es_dataset_get
    mov eax, 1
    jmp .ret

.p_node_const:
    ; Node.ELEMENT_NODE=1, TEXT_NODE=3, COMMENT_NODE=8, DOCUMENT_NODE=9, DOCUMENT_FRAGMENT_NODE=11
    mov dword [r15 + VAL_TYPE], JVT_INT
    mov eax, 1
    cmp r14, 12
    je .pnc_el
    cmp r14, 9
    je .pnc_tx
    cmp r14, 13
    je .pnc_doc
    cmp r14, 22
    je .pnc_fr
    jmp .miss
.pnc_el:  mov qword [r15 + VAL_DATA], 1
          jmp .ret
.pnc_tx:  mov qword [r15 + VAL_DATA], 3
          jmp .ret
.pnc_doc: mov qword [r15 + VAL_DATA], 9
          jmp .ret
.pnc_fr:  mov qword [r15 + VAL_DATA], 11
          jmp .ret

.ret_empty:
    lea rax, [rel s_empty]
    xor ecx, ecx
.ret_str:
    mov dword [r15 + VAL_TYPE], JVT_STR
    mov [r15 + VAL_DATA], rax
    mov [r15 + VAL_LEN], rcx
    mov eax, 1
    jmp .ret
.miss:
    xor eax, eax
.ret:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; es_dataset_get(rdi=vm, esi=node_idx, rdx=camel_key, rcx=klen, r8=out_val)
; es_dataset_set(rdi=vm, esi=node_idx, rdx=camel_key, rcx=klen, r8=val_ptr)
; Converts camelCase <-> data-kebab-case
; ============================================================================
es_camel_to_data:
    ; rdi=out_buf (128B), rsi=camel_ptr, rdx=camel_len -> rax=out_len
    mov dword [rdi], 'data'
    mov byte [rdi + 4], '-'
    mov rax, 5
    xor rcx, rcx
.l:
    cmp rcx, rdx
    jae .d
    cmp rax, 120
    jae .d
    movzx r8d, byte [rsi + rcx]
    cmp r8b, 'A'
    jb .em
    cmp r8b, 'Z'
    ja .em
    mov byte [rdi + rax], '-'
    inc rax
    add r8b, 32
.em:
    mov [rdi + rax], r8b
    inc rax
    inc rcx
    jmp .l
.d:
    mov byte [rdi + rax], 0
    ret

es_dataset_get:
    push rbx
    push r12
    sub rsp, 160                ; [rsp..127]=attr_name, [rsp+128]=p, [rsp+136]=l
    mov rbx, rdi
    mov r12, r8
    push rsi
    mov rdi, rsp
    add rdi, 8
    mov rsi, rdx
    mov rdx, rcx
    call es_camel_to_data
    pop rsi
    mov rdi, [rbx + VM_DOC]
    mov rdx, rsp
    mov rcx, rax
    lea r8, [rsp + 128]
    lea r9, [rsp + 136]
    call dom_get_attr
    test eax, eax
    jz .done
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov rax, [rsp + 128]
    mov [r12 + VAL_DATA], rax
    mov rax, [rsp + 136]
    mov [r12 + VAL_LEN], rax
.done:
    add rsp, 160
    pop r12
    pop rbx
    ret

es_dataset_set:
    push rbx
    push r12
    push r13
    sub rsp, 160
    mov rbx, rdi
    mov r12d, esi
    mov r13, r8
    mov rdi, rsp
    mov rsi, rdx
    mov rdx, rcx
    call es_camel_to_data
    mov [rsp + 144], rax        ; attr_len
    mov rdi, rbx
    mov rsi, r13
    lea rdx, [rsp + 128]
    lea rcx, [rsp + 136]
    call val_to_str
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    mov rdx, rsp
    mov rcx, [rsp + 144]
    mov r8, [rsp + 128]
    mov r9, [rsp + 136]
    call dom_set_attr
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    add rsp, 160
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; es_style_method(rdi=vm, rsi=pf, rdx=out_val)
; Supports el.style.setProperty(k,v), removeProperty(k), getPropertyValue(k)
; ============================================================================
es_style_method:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_setProperty]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .chk_rem
    cmp qword [r12 + PF_ARGC], 2
    jb .done
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp + 16]
    lea rcx, [rsp + 24]
    call val_to_str
    ; CSSOM: setProperty(k, "") or setProperty(k, null/undefined) removes k
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_NULL
    jne .sp_go
.sp_clr:
    mov qword [rsp + 24], 0
.sp_go:
    mov rdi, [rbx + VM_DOC]
    mov esi, [r12 + PF_OBJ + VAL_EXTRA]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    mov r8, [rsp + 16]
    mov r9, [rsp + 24]
    call vm_dom_style_update
    jmp .done
.chk_rem:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_remProperty]
    mov ecx, 14
    call str_eq
    test eax, eax
    jz .chk_gpv
    mov dword [r13 + VAL_TYPE], JVT_STR
    lea rax, [rel s_empty]
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [rbx + VM_DOC]
    mov esi, [r12 + PF_OBJ + VAL_EXTRA]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    lea r8, [rel s_empty]
    xor r9d, r9d
    call vm_dom_style_update
    jmp .done
.chk_gpv:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_getPropVal]
    mov ecx, 16
    call str_eq
    test eax, eax
    jz .done
    mov dword [r13 + VAL_TYPE], JVT_STR
    lea rax, [rel s_empty]
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov qword [rsp + 16], 0
    mov qword [rsp + 24], 0
    mov rdi, [rbx + VM_DOC]
    mov esi, [r12 + PF_OBJ + VAL_EXTRA]
    lea rdx, [rel s_style_attr]
    mov ecx, 5
    lea r8, [rsp + 16]
    lea r9, [rsp + 24]
    call dom_get_attr
    mov r14, [rsp + 16]
    mov r15, [rsp + 24]
    test r14, r14
    jz .done
    add r15, r14
.gpv_lp:
    cmp r14, r15
    jae .done
    movzx eax, byte [r14]
    cmp al, ' '
    jbe .gpv_sk
    cmp al, ';'
    je .gpv_sk
    jmp .gpv_ds
.gpv_sk:
    inc r14
    jmp .gpv_lp
.gpv_ds:
    mov r8, r14
    xor r9, r9
    mov r10, r14
.gpv_sc:
    cmp r10, r15
    jae .gpv_de
    movzx eax, byte [r10]
    cmp al, ';'
    je .gpv_de
    cmp al, ':'
    jne .gpv_sn
    test r9, r9
    jnz .gpv_sn
    mov r9, r10
.gpv_sn:
    inc r10
    jmp .gpv_sc
.gpv_de:
    mov r14, r10
    cmp r14, r15
    jae .gpv_cc
    inc r14
.gpv_cc:
    test r9, r9
    jz .gpv_lp
    mov rdx, r9
.gpv_kt:
    cmp rdx, r8
    jbe .gpv_lp
    cmp byte [rdx - 1], ' '
    ja .gpv_kc
    dec rdx
    jmp .gpv_kt
.gpv_kc:
    sub rdx, r8
    push r9
    push r10
    mov rdi, r8
    mov rsi, rdx
    mov rdx, [rsp + 16]
    mov rcx, [rsp + 24]
    call str_eq_ci
    pop r10
    pop r9
    test eax, eax
    jz .gpv_lp
    inc r9
.gpv_vl:
    cmp r9, r10
    jae .gpv_vdone
    cmp byte [r9], ' '
    ja .gpv_vr
    inc r9
    jmp .gpv_vl
.gpv_vr:
    cmp r10, r9
    jbe .gpv_vdone
    cmp byte [r10 - 1], ' '
    ja .gpv_vdone
    dec r10
    jmp .gpv_vr
.gpv_vdone:
    sub r10, r9
    mov rdi, rbx
    mov rsi, r9
    mov rdx, r10
    push r10
    call vm_arena_strdup
    pop r10
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r10
.done:
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; es_exec_ctor(rdi=vm, rsi=pf, rdx=out_val) -> eax = 1 handled, 0 not handled
; Handles Symbol, Proxy, WeakMap, WeakSet, BigInt, Error subclasses, String,
; Number, Boolean, Array, Object, Date, MessageChannel, AbortController,
; Headers, Response, XMLHttpRequest, Event, CustomEvent, RTCPeerConnection,
; queueMicrotask, setInterval, clearInterval, clearTimeout, isNaN, isFinite,
; encodeURIComponent, decodeURIComponent
; ============================================================================
es_exec_ctor:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 80
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rax, [r12 + PF_OBJ + VAL_DATA]

    cmp rax, OBJ_SYMBOL_CTOR
    je .c_symbol
    cmp rax, OBJ_PROXY_CTOR
    je .c_proxy
    cmp rax, OBJ_WEAKMAP_CTOR
    je .c_weakmap
    cmp rax, OBJ_WEAKSET_CTOR
    je .c_weakset
    cmp rax, OBJ_BIGINT_CTOR
    je .c_bigint
    cmp rax, OBJ_ERROR_CTOR
    je .c_err
    cmp rax, OBJ_TYPEERROR_CTOR
    je .c_terr
    cmp rax, OBJ_RANGEERROR_CTOR
    je .c_rerr
    cmp rax, OBJ_SYNTAXERR_CTOR
    je .c_serr
    cmp rax, OBJ_REFERROR_CTOR
    je .c_referr
    cmp rax, OBJ_STRING_CTOR
    je .c_string
    cmp rax, OBJ_NUMBER_CTOR
    je .c_number
    cmp rax, OBJ_BOOLEAN_CTOR
    je .c_boolean
    cmp rax, OBJ_ARRAY_NS
    je .c_array
    cmp rax, OBJ_OBJECT_NS
    je .c_object
    cmp rax, OBJ_DATE_CTOR
    je .c_date
    cmp rax, OBJ_MSGCHAN_CTOR
    je .c_msgchan
    cmp rax, OBJ_ABORTCTRL_CTOR
    je .c_abortctrl
    cmp rax, OBJ_HEADERS_CTOR
    je .c_headers
    cmp rax, OBJ_RESPONSE_CTOR
    je .c_response
    cmp rax, OBJ_XHR_CTOR
    je .c_xhr
    cmp rax, OBJ_EVENT_CTOR
    je .c_event
    cmp rax, OBJ_CUSTOMEV_CTOR
    je .c_customev
    cmp rax, OBJ_RTCPC_CTOR
    je .c_rtcpc
    cmp rax, OBJ_QUEUEMT_FN
    je .c_queuemt
    cmp rax, OBJ_SETINTERVAL_FN
    je .c_setinterval
    cmp rax, OBJ_CLEARINTERVAL_F
    je .c_cleartimer
    cmp rax, OBJ_CLEARTIMEOUT_FN
    je .c_cleartimer
    cmp rax, OBJ_CANCELRAF_FN
    je .c_cancelraf
    cmp rax, OBJ_ISNAN_FN
    je .c_isnan
    cmp rax, OBJ_ISFINITE_FN
    je .c_isfinite
    cmp rax, OBJ_ENC_URIC_FN
    je .c_enc_uri
    cmp rax, OBJ_DEC_URIC_FN
    je .c_dec_uri
    cmp rax, OBJ_ENC_URI_FN
    je .c_enc_uri
    cmp rax, OBJ_DEC_URI_FN
    je .c_dec_uri
    cmp rax, OBJ_DOMPARSER_CTOR
    je .c_domparser
    cmp rax, OBJ_DOCFRAG_CTOR
    je .c_docfrag
    cmp rax, OBJ_TEXTENC_CTOR
    je .c_textenc
    cmp rax, OBJ_TEXTDEC_CTOR
    je .c_textdec
    cmp rax, OBJ_URL_CTOR
    je .c_url
    cmp rax, OBJ_FORMDATA_CTOR
    je .c_headers
    cmp rax, OBJ_MEDIASOURCE_CTOR
    je .c_mediasource
    cmp rax, OBJ_RESIZEOBS_CTOR
    je .c_resizeobs
    cmp rax, OBJ_INTEROBS_CTOR
    je .c_interobs
    cmp rax, OBJ_STRUCTCLONE_FN
    je .c_structclone
    cmp rax, OBJ_MATCHMEDIA_FN
    je .c_matchmedia
    cmp rax, OBJ_EVENTTARGET_CTOR
    je .c_eventtarget
    cmp rax, OBJ_IMAGE_CTOR
    je .c_image
    cmp rax, OBJ_AUDIO_CTOR
    je .c_audio
    xor eax, eax
    jmp .ret

.c_symbol:
    mov eax, [rbx + VM_SYM_COUNT]
    cmp eax, VM_MAX_SYMS
    jae .handled
    mov r14d, eax
    inc dword [rbx + VM_SYM_COUNT]
    imul rcx, r14, SYM_SIZE
    lea r15, [rbx + VM_SYMS_OFF + rcx]
    mov qword [r15 + SYM_DESC_PTR], 0
    mov qword [r15 + SYM_DESC_LEN], 0
    mov dword [r15 + SYM_IS_REG], 0
    cmp qword [r12 + PF_ARGC], 1
    jb .csym_ret
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NULL
    je .csym_ret
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rax, [rsp]
    mov [r15 + SYM_DESC_PTR], rax
    mov rax, [rsp + 8]
    mov [r15 + SYM_DESC_LEN], rax
.csym_ret:
    inc r14d                    ; 1-based sym_id
    mov dword [r13 + VAL_TYPE], JVT_SYMBOL
    mov [r13 + VAL_DATA], r14
    mov qword [r13 + VAL_LEN], 0
    jmp .handled

.c_proxy:
    ; new Proxy(target, handler) — store raw target in "__ptgt__" BEFORE setting OBJF_PROXY!
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    imul rcx, r14, HOBJ_SIZE
    mov qword [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], -1
    mov qword [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], -1
    cmp qword [r12 + PF_ARGC], 2
    jb .cpr_flag
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_ptgt_es]
    mov ecx, 8
    lea r8, [r12 + PF_ARGS]
    call vm_hobj_define
    imul rcx, r14, HOBJ_SIZE
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .cpr_h
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rax
.cpr_h:
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_HOBJ
    jne .cpr_flag
    mov eax, [r12 + PF_ARGS + VAL_SIZE + VAL_DATA]
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], rax
.cpr_flag:
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_PROXY
.cpr_ret:
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_weakmap:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov r15d, eax               ; keys_arr
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new            ; vals_arr
    mov [rsp + 72], eax
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_MAP | OBJF_WEAKMAP
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r15
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], rax
    ; Populate optional iterable array [[k, v], ...]
    cmp qword [r12 + PF_ARGC], 1
    jb .cwm_ret
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    jne .cwm_ret
    sub rsp, 96                 ; [rsp..23]=entry, [rsp+24..47]=key, [rsp+48..71]=val, [rsp+72]=entry_arr, [rsp+76]=idx, [rsp+80]=len
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov eax, [r11 +  rax + HARR_LEN]
    pop r11
    mov [rsp + 80], eax
    mov dword [rsp + 76], 0
.cwm_l:
    mov ecx, [rsp + 76]
    cmp ecx, [rsp + 80]
    jae .cwm_done
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    mov edx, ecx
    mov rcx, rsp
    call vm_harr_get
    cmp dword [rsp + VAL_TYPE], JVT_ARR
    jne .cwm_n
    mov eax, [rsp + VAL_DATA]
    mov [rsp + 72], eax
    mov rdi, rbx
    mov esi, eax
    xor edx, edx
    lea rcx, [rsp + 24]         ; key
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 72]
    mov edx, 1
    lea rcx, [rsp + 48]         ; val
    call vm_harr_get
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rsp + 24]
    call vm_harr_push
    mov rdi, rbx
    mov esi, [rsp + 96 + 72]
    lea rdx, [rsp + 48]
    call vm_harr_push
.cwm_n:
    inc dword [rsp + 76]
    jmp .cwm_l
.cwm_done:
    add rsp, 96
.cwm_ret:
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_weakset:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov r15d, eax
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_SET | OBJF_WEAKSET
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r15
    cmp qword [r12 + PF_ARGC], 1
    jb .cws_ret
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    jne .cws_ret
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov edx, [r11 +  rax + HARR_LEN]
    pop r11
    xor ecx, ecx
.cws_l:
    cmp ecx, edx
    jae .cws_ret
    push rcx
    push rdx
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    mov edx, ecx
    lea rcx, [rsp + 16]
    call vm_harr_get
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rsp + 16]
    call vm_harr_push
    pop rdx
    pop rcx
    inc ecx
    jmp .cws_l
.cws_ret:
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_bigint:
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .cbi_st
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
.cbi_st:
    mov dword [r13 + VAL_TYPE], JVT_BIGINT
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
    jmp .handled

.c_err:    lea r14, [rel s_Error]
           mov r15d, 5
           mov qword [rsp + 56], OBJ_ERROR_CTOR
           jmp .c_err_go
.c_terr:   lea r14, [rel s_TypeError]
           mov r15d, 9
           mov qword [rsp + 56], OBJ_TYPEERROR_CTOR
           jmp .c_err_go
.c_rerr:   lea r14, [rel s_RangeError]
           mov r15d, 10
           mov qword [rsp + 56], OBJ_RANGEERROR_CTOR
           jmp .c_err_go
.c_serr:   lea r14, [rel s_SyntaxError]
           mov r15d, 11
           mov qword [rsp + 56], OBJ_SYNTAXERR_CTOR
           jmp .c_err_go
.c_referr: lea r14, [rel s_ReferenceError]
           mov r15d, 14
           mov qword [rsp + 56], OBJ_REFERROR_CTOR
.c_err_go:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov [rsp + 48], eax
    imul rcx, rax, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_ERROR
    ; .name
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], r14
    mov [rsp + VAL_LEN], r15
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel s_name]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
    ; .message
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel s_empty]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    cmp qword [r12 + PF_ARGC], 1
    jb .cer_m
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NULL
    je .cer_m
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call val_to_str
    mov rax, [rsp + 32]
    mov [rsp + VAL_DATA], rax
    mov rax, [rsp + 40]
    mov [rsp + VAL_LEN], rax
.cer_m:
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel s_message]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_set
    ; .stack = name
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], r14
    mov [rsp + VAL_LEN], r15
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel s_stack]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_set
    ; __proto__ = Error.prototype
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_PROTO_ERR]
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    ; .constructor = ctor OBJ_*
    mov dword [rsp + VAL_TYPE], JVT_OBJ
    mov rax, [rsp + 56]
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel s_constructor]
    mov ecx, 11
    mov r8, rsp
    call vm_hobj_set
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 48]
    mov [r13 + VAL_DATA], rax
    jmp .handled

.c_string:
    cmp qword [r12 + PF_ARGC], 1
    jb .cstr_e
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov rax, [rsp]
    mov [r13 + VAL_DATA], rax
    mov rax, [rsp + 8]
    mov [r13 + VAL_LEN], rax
    jmp .cstr_box
.cstr_e:
    mov dword [r13 + VAL_TYPE], JVT_STR
    lea rax, [rel s_empty]
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
.cstr_box:
    cmp dword [r12 + PF_IS_NEW], 0
    je .handled
    mov r14d, [rbx + VM_PROTO_STR]
    jmp .c_box_prim

.c_number:
    cmp qword [r12 + PF_ARGC], 1
    jb .cnum_0
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_FLOAT
    je .cnum_cp
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_INT
    je .cnum_cp
    lea rdi, [r12 + PF_ARGS]
    call val_to_f64
    ucomisd xmm0, xmm0
    jp .cnum_f
    cvttsd2si rax, xmm0
    cvtsi2sd xmm1, rax
    ucomisd xmm0, xmm1
    jp .cnum_f
    jne .cnum_f
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .cnum_box
.cnum_f:
    mov dword [r13 + VAL_TYPE], JVT_FLOAT
    movsd [r13 + VAL_DATA], xmm0
    jmp .cnum_box
.cnum_cp:
    mov rdi, r13
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    jmp .cnum_box
.cnum_0:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov qword [r13 + VAL_DATA], 0
.cnum_box:
    cmp dword [r12 + PF_IS_NEW], 0
    je .handled
    mov r14d, [rbx + VM_PROTO_NUM]
    jmp .c_box_prim

.c_boolean:
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .cbool_s
    lea rdi, [r12 + PF_ARGS]
    call val_is_truthy
.cbool_s:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    cmp dword [r12 + PF_IS_NEW], 0
    je .handled
    mov r14d, [rbx + VM_PROTO_OBJ]

.c_box_prim:
    ; Box primitive in [r13] into an HOBJ with __prim__ and __proto__=r14d
    mov rdi, rsp
    mov rsi, r13
    call val_copy
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r15d, eax
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_prim_key]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r14
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r15
    jmp .handled

.c_array:
    ; Array(n) or Array(a, b, ...)
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .handled
    mov r14d, eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    cmp qword [r12 + PF_ARGC], 1
    jne .carr_items
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_INT
    jne .carr_items
    mov r15, [r12 + PF_ARGS + VAL_DATA]
    test r15, r15
    js .handled
    cmp r15, 65535
    ja .handled
    mov rdi, rsp
    call val_set_null
    xor ecx, ecx
.carr_fill:
    cmp rcx, r15
    jae .handled
    push rcx
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rsp + 8]
    call vm_harr_push
    pop rcx
    inc rcx
    jmp .carr_fill
.carr_items:
    xor r15, r15
.carr_il:
    cmp r15, [r12 + PF_ARGC]
    jae .handled
    imul rax, r15, VAL_SIZE
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [r12 + PF_ARGS + rax]
    call vm_harr_push
    inc r15
    jmp .carr_il

.c_object:
    cmp qword [r12 + PF_ARGC], 1
    jb .cobj_new
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    je .cobj_cp
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    je .cobj_cp
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_FN
    je .cobj_cp
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NULL
    je .cobj_new
    mov rdi, r13
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    mov r14d, [rbx + VM_PROTO_OBJ]
    jmp .c_box_prim
.cobj_new:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    jmp .handled
.cobj_cp:
    mov rdi, r13
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    jmp .handled

.c_date:
    ; Date() called without `new` returns string per ES spec!
    cmp dword [r12 + PF_IS_NEW], 0
    jne .cd_obj
    mov dword [r13 + VAL_TYPE], JVT_STR
    lea rax, [rel s_iso_anchor]
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 24
    jmp .handled
.cd_obj:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .dt_now
    je .dt_one
    ; new Date(y, m[, d[, h[, min[, s]]]]) -> rough UTC epoch ms
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    sub rax, 1970
    imul rax, 365
    mov r15, rax
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    imul rax, 30
    add r15, rax
    cmp qword [r12 + PF_ARGC], 3
    jb .dt_days_ms
    lea rdi, [r12 + PF_ARGS + VAL_SIZE * 2]
    call val_to_int
    dec rax
    add r15, rax
.dt_days_ms:
    imul rax, r15, 86400000
    jmp .dt_store
.dt_one:
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_STR
    jne .dt_one_num
    mov rdi, [r12 + PF_ARGS + VAL_DATA]
    mov rsi, [r12 + PF_ARGS + VAL_LEN]
    call es_parse_iso_date
    test edx, edx
    jnz .dt_store
.dt_one_num:
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    jmp .dt_store
.dt_now:
    call sys_now_us
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov rcx, 1767225600000      ; epoch ms anchor
    add rax, rcx
.dt_store:
    imul rcx, r14, HOBJ_SIZE
    mov edx, OBJF_DATE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], edx
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rax
    ; Link __proto__ = g_proto_date so Date instances inherit getHours/getMinutes/getSeconds/etc.!
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rel g_proto_date]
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
    jmp .handled

.c_msgchan:
    ; new MessageChannel() -> { port1, port2 } (CRITICAL for React 18 Scheduler!)
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax               ; ch obj
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r15d, eax               ; port1
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov [rsp + 48], eax         ; port2
    ; Link port1 <-> port2 via HOBJ_EXTRA (peer port obj_id)
    imul rcx, r15, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_MSGPORT
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rax
    imul rcx, rax, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_MSGPORT
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r15
    ; ch.port1 = port1, ch.port2 = port2
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r15
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_port1]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_set
    mov eax, [rsp + 48]
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_port2]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_set
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_abortctrl:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax               ; ctrl
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r15d, eax               ; signal
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_ABORTCTRL
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r15
    ; signal.aborted = false + EventTarget methods on signal!
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov qword [rsp + VAL_DATA], 0
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_aborted]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r15d
    call _es_attach_event_target
    ; ctrl.signal = signal
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r15
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_signal]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_headers:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov r15d, eax
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_HEADERS
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r15
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], rax
    ; If init object passed, copy its own props
    cmp qword [r12 + PF_ARGC], 1
    jb .chdr_ret
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .chdr_ret
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    lea r8, [rbx + VM_OBJS_OFF + rcx]
    xor r9d, r9d
.chdr_cp:
    cmp r9d, [r8 + HOBJ_PROP_COUNT]
    jae .chdr_ret
    imul rdx, r9, PROP_SIZE
    push r8
    push r9
    mov dword [rsp + 16 + VAL_TYPE], JVT_STR
    mov r10, [r8 + HOBJ_PROPS_PTR]
    mov rax, [r10 + rdx + PROP_KEY_PTR]
    mov [rsp + 16 + VAL_DATA], rax
    mov rax, [r10 + rdx + PROP_KEY_LEN]
    mov [rsp + 16 + VAL_LEN], rax
    push rdx
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rsp + 24]
    call vm_harr_push
    pop rdx
    mov r8, [rsp + 8]
    mov r10, [r8 + HOBJ_PROPS_PTR]
    imul rcx, r14, HOBJ_SIZE
    mov esi, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2]
    mov rdi, rbx
    lea rdx, [r10 + rdx + PROP_VAL]
    call vm_harr_push
    pop r9
    pop r8
    inc r9d
    jmp .chdr_cp
.chdr_ret:
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_response:
    ; new Response(body, init)
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_RESPONSE
    lea rax, [rel s_empty]
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rax
    mov qword [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], 0
    cmp qword [r12 + PF_ARGC], 1
    jb .cresp_st
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    imul rcx, r14, HOBJ_SIZE
    mov rax, [rsp]
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rax
    mov rax, [rsp + 8]
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], rax
.cresp_st:
    mov r15d, 200
    cmp qword [r12 + PF_ARGC], 2
    jb .cresp_p
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_HOBJ
    jne .cresp_p
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_SIZE + VAL_DATA]
    lea rdx, [rel s_status]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .cresp_p
    mov rdi, rsp
    call val_to_int
    mov r15d, eax
.cresp_p:
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov [rsp + VAL_DATA], r15
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_status]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set
    xor eax, eax
    cmp r15d, 200
    jb .cresp_ok
    cmp r15d, 299
    ja .cresp_ok
    mov eax, 1
.cresp_ok:
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_ok]
    mov ecx, 2
    mov r8, rsp
    call vm_hobj_set
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_xhr:
    ; new XMLHttpRequest() (used by htmx.min.js!)
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_XHR
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov qword [rsp + VAL_DATA], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_readyState]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_status]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel s_empty]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_responseText]
    mov ecx, 12
    mov r8, rsp
    call vm_hobj_set
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_event:
    xor r15d, r15d              ; is_custom = 0
    jmp .c_ev_go
.c_customev:
    mov r15d, 1                 ; is_custom = 1
.c_ev_go:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_EVENT
    ; Link event.__proto__ = Event.prototype (VM_PROTO_EVT)
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_PROTO_EVT]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_define
    ; .type
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel s_empty]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    cmp qword [r12 + PF_ARGC], 1
    jb .cev_set_t
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call val_to_str
    mov rax, [rsp + 32]
    mov [rsp + VAL_DATA], rax
    mov rax, [rsp + 40]
    mov [rsp + VAL_LEN], rax
.cev_set_t:
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_type]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
    ; Defaults: bubbles=false, cancelable=false, defaultPrevented=false
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov qword [rsp + VAL_DATA], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_bubbles]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_cancelable]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_defaultPrevented]
    mov ecx, 16
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_dunder_stopped]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_dunder_immstop]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    ; Parse opts object (arg 1): {bubbles, cancelable, detail}
    cmp qword [r12 + PF_ARGC], 2
    jb .cev_proto
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_HOBJ
    jne .cev_proto
    mov eax, [r12 + PF_ARGS + VAL_SIZE + VAL_DATA]
    mov [rsp + 48], eax
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_bubbles]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .cev_c
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_bubbles]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_set
.cev_c:
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel s_cancelable]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .cev_d
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_cancelable]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_set
.cev_d:
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel s_detail]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .cev_proto
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_detail]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set
.cev_proto:
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_PROTO_EVT]
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_rtcpc:
    ; new RTCPeerConnection() -> extern webrtc_create_peer()
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    call webrtc_create_peer
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_RTCPC
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rax
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel s_new]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 3
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_connState]
    mov ecx, 15
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_iceConnState]
    mov ecx, 18
    mov r8, rsp
    call vm_hobj_set
    ; Track active peer HOBJ for automatic STUN/DTLS/SCTP polling
    mov eax, [rel g_rtc_peer_count]
    cmp eax, 8
    jae .rtcpc_tracked
    lea rcx, [rel g_rtc_peer_hobjs]
    mov [rcx + rax*4], r14d
    inc eax
    mov [rel g_rtc_peer_count], eax
.rtcpc_tracked:
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_queuemt:
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_FN
    jne .handled
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    mov edx, -1
    xor ecx, ecx
    xor r8d, r8d
    call vm_enqueue_mt
    jmp .handled

.c_setinterval:
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_FN
    jne .handled
    mov r14, 16
    cmp qword [r12 + PF_ARGC], 2
    jb .si_reg
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    cmp rax, 1
    jl .si_reg
    mov r14, rax
.si_reg:
    call sys_now_us
    xor edx, edx
    mov ecx, 1000
    div rcx
    add rax, r14                ; due_ms
    mov r15, rax
    xor ecx, ecx
.si_find:
    cmp ecx, VM_MAX_TIMERS
    jae .handled
    imul rdx, rcx, TMR_SIZE
    cmp dword [rbx + VM_TIMERS_OFF + rdx + TMR_ACTIVE], 0
    je .si_claim
    inc ecx
    jmp .si_find
.si_claim:
    inc dword [rbx + VM_NEXT_TMR_ID]
    mov eax, [rbx + VM_NEXT_TMR_ID]
    mov dword [rbx + VM_TIMERS_OFF + rdx + TMR_ACTIVE], 1
    mov r8d, [r12 + PF_ARGS + VAL_DATA]
    mov [rbx + VM_TIMERS_OFF + rdx + TMR_FN_IDX], r8d
    mov [rbx + VM_TIMERS_OFF + rdx + TMR_DUE_MS], r15
    mov [rbx + VM_TIMERS_OFF + rdx + TMR_INTERVAL_MS], r14
    mov [rbx + VM_TIMERS_OFF + rdx + TMR_ID], eax
    mov dword [rbx + VM_TIMERS_OFF + rdx + TMR_IS_INTERVAL], 1
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .handled

.c_cleartimer:
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    xor ecx, ecx
.ct_l:
    cmp ecx, VM_MAX_TIMERS
    jae .handled
    imul rdx, rcx, TMR_SIZE
    cmp dword [rbx + VM_TIMERS_OFF + rdx + TMR_ACTIVE], 0
    je .ct_n
    cmp [rbx + VM_TIMERS_OFF + rdx + TMR_ID], eax
    jne .ct_n
    mov dword [rbx + VM_TIMERS_OFF + rdx + TMR_ACTIVE], 0
    jmp .handled
.ct_n:
    inc ecx
    jmp .ct_l

.c_cancelraf:
    jmp .c_cleartimer

.c_isnan:
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .cnan_true
    mov ecx, [r12 + PF_ARGS + VAL_TYPE]
    cmp ecx, JVT_FLOAT
    jne .cnan_chk_u
    movsd xmm0, [r12 + PF_ARGS + VAL_DATA]
    ucomisd xmm0, xmm0
    setp al
    jmp .cnan_st
.cnan_chk_u:
    cmp ecx, JVT_NULL
    jne .cnan_st
    cmp qword [r12 + PF_ARGS + VAL_DATA], 0
    jne .cnan_st
.cnan_true:
    mov eax, 1
.cnan_st:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled

.c_isfinite:
    mov eax, 1
    cmp qword [r12 + PF_ARGC], 1
    jb .cf_f
    mov ecx, [r12 + PF_ARGS + VAL_TYPE]
    cmp ecx, JVT_FLOAT
    jne .cf_st
    mov rax, [r12 + PF_ARGS + VAL_DATA]
    shr rax, 52
    and eax, 0x7FF
    cmp eax, 0x7FF
    setne al
    movzx eax, al
    jmp .cf_st
.cf_f:
    xor eax, eax
.cf_st:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled

.c_enc_uri:
    ; Minimal percent-encoder for encodeURIComponent / encodeURI
    cmp qword [r12 + PF_ARGC], 1
    jb .cstr_e
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rsi, [rsp + 8]
    imul rsi, 3
    inc rsi
    mov rdi, rbx
    call vm_arena_alloc
    test rax, rax
    jz .handled
    mov r14, rax
    mov r8, [rsp]
    mov r9, [rsp + 8]
    xor r10, r10
    xor r11, r11
.eu_l:
    cmp r10, r9
    jae .eu_d
    movzx eax, byte [r8 + r10]
    ; Unreserved: A-Z a-z 0-9 - _ . ! ~ * ' ( )
    cmp al, 'A'
    jb .eu_d2
    cmp al, 'Z'
    jbe .eu_lit
.eu_d2:
    cmp al, 'a'
    jb .eu_d3
    cmp al, 'z'
    jbe .eu_lit
.eu_d3:
    cmp al, '0'
    jb .eu_d4
    cmp al, '9'
    jbe .eu_lit
.eu_d4:
    cmp al, '-'
    je .eu_lit
    cmp al, '_'
    je .eu_lit
    cmp al, '.'
    je .eu_lit
    cmp al, '~'
    je .eu_lit
    mov byte [r14 + r11], '%'
    lea rcx, [rel s_base36_digits]
    mov edx, eax
    shr edx, 4
    mov dl, [rcx + rdx]
    cmp dl, 'a'
    jb .eu_h1
    sub dl, 32
.eu_h1:
    mov [r14 + r11 + 1], dl
    and eax, 15
    mov dl, [rcx + rax]
    cmp dl, 'a'
    jb .eu_h2
    sub dl, 32
.eu_h2:
    mov [r14 + r11 + 2], dl
    add r11, 3
    jmp .eu_n
.eu_lit:
    mov [r14 + r11], al
    inc r11
.eu_n:
    inc r10
    jmp .eu_l
.eu_d:
    mov byte [r14 + r11], 0
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], r14
    mov [r13 + VAL_LEN], r11
    jmp .handled

.c_dec_uri:
    cmp qword [r12 + PF_ARGC], 1
    jb .cstr_e
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rsi, [rsp + 8]
    inc rsi
    mov rdi, rbx
    call vm_arena_alloc
    test rax, rax
    jz .handled
    mov r14, rax
    mov r8, [rsp]
    mov r9, [rsp + 8]
    xor r10, r10
    xor r11, r11
.du_l:
    cmp r10, r9
    jae .du_d
    movzx eax, byte [r8 + r10]
    cmp al, '%'
    jne .du_lit
    lea rcx, [r10 + 2]
    cmp rcx, r9
    jae .du_lit
    movzx ecx, byte [r8 + r10 + 1]
    call .hex_nib
    shl eax, 4
    mov edx, eax
    movzx ecx, byte [r8 + r10 + 2]
    call .hex_nib
    or eax, edx
    mov [r14 + r11], al
    inc r11
    add r10, 3
    jmp .du_l
.du_lit:
    mov [r14 + r11], al
    inc r11
    inc r10
    jmp .du_l
.du_d:
    mov byte [r14 + r11], 0
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], r14
    mov [r13 + VAL_LEN], r11
    jmp .handled
.hex_nib:
    mov eax, ecx
    cmp al, '9'
    jbe .hn_d
    or al, 32
    sub al, 'a' - 10
    and eax, 15
    ret
.hn_d:
    sub al, '0'
    and eax, 15
    ret

.c_url:
    ; new URL(input, base?) -> HOBJ { href, origin, pathname }
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax               ; url_obj_id
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]              ; rel_ptr
    lea rcx, [rsp + 8]          ; rel_len
    call val_to_str
    ; Resolve against arg1 (if given) or g_loc_href
    sub rsp, URL_SIZE + 32
    cmp qword [r12 + PF_ARGC], 2
    jb .cu_use_loc
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_NULL
    je .cu_use_loc
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp + URL_SIZE]
    lea rcx, [rsp + URL_SIZE + 8]
    call val_to_str
    mov rdi, [rsp + URL_SIZE]
    mov rsi, [rsp + URL_SIZE + 8]
    mov rdx, rsp
    call url_parse
    test rax, rax
    jns .cu_do_res
.cu_use_loc:
    mov rdi, rbx
    call es_sync_loc
    lea rdi, [rel g_loc_href]
    mov esi, [rel g_loc_href_len]
    mov rdx, rsp
    call url_parse
    test rax, rax
    js .cu_raw
.cu_do_res:
    mov rdi, rsp
    mov rsi, [rsp + URL_SIZE + 32 + 0]
    mov rdx, [rsp + URL_SIZE + 32 + 8]
    lea rcx, [r12 + PF_SCRATCH]
    mov r8d, 1020
    call url_resolve
    test rax, rax
    jg .cu_got_href
.cu_raw:
    mov rax, [rsp + URL_SIZE + 32 + 8]
    cmp rax, 1020
    jbe .cu_cp
    mov eax, 1020
.cu_cp:
    push rax
    lea rdi, [r12 + PF_SCRATCH]
    mov rsi, [rsp + 8 + URL_SIZE + 32 + 0]
    mov rdx, rax
    call mem_copy
    pop rax
    mov byte [r12 + PF_SCRATCH + rax], 0
.cu_got_href:
    mov r15, rax                ; full href len in PF_SCRATCH
    add rsp, URL_SIZE + 32
    ; Dup href into arena & store .href
    mov rdi, rbx
    lea rsi, [r12 + PF_SCRATCH]
    mov rdx, r15
    call vm_arena_strdup
    mov [rsp + 16], rax         ; href_ptr
    mov [rsp + 24], r15         ; href_len
    mov dword [rsp + 32 + VAL_TYPE], JVT_STR
    mov [rsp + 32 + VAL_DATA], rax
    mov [rsp + 32 + VAL_LEN], r15
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_href]
    mov ecx, 4
    lea r8, [rsp + 32]
    call vm_hobj_set
    ; Extract origin (up to 3rd '/') and pathname from [rsp+16..24]
    mov r8, [rsp + 16]
    mov r9, [rsp + 24]
    xor rcx, rcx
.cu_sc:
    cmp rcx, r9
    jae .cu_no_orig
    cmp byte [r8 + rcx], ':'
    je .cu_col
    inc rcx
    jmp .cu_sc
.cu_col:
    add rcx, 3
    cmp rcx, r9
    jae .cu_no_orig
.cu_oe:
    cmp rcx, r9
    jae .cu_got_orig
    movzx eax, byte [r8 + rcx]
    cmp al, '/'
    je .cu_got_orig
    cmp al, '?'
    je .cu_got_orig
    cmp al, '#'
    je .cu_got_orig
    inc rcx
    jmp .cu_oe
.cu_got_orig:
    mov [rsp + 8], rcx          ; origin_len
    mov rdi, rbx
    mov rsi, r8
    mov rdx, rcx
    call vm_arena_strdup
    mov dword [rsp + 32 + VAL_TYPE], JVT_STR
    mov [rsp + 32 + VAL_DATA], rax
    mov rax, [rsp + 8]
    mov [rsp + 32 + VAL_LEN], rax
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_origin]
    mov ecx, 6
    lea r8, [rsp + 32]
    call vm_hobj_set
    ; pathname = rest from origin_len up to '?' or '#'
    mov r8, [rsp + 16]
    mov r9, [rsp + 24]
    mov rcx, [rsp + 8]
    mov rdx, rcx
.cu_pe:
    cmp rdx, r9
    jae .cu_sp
    movzx eax, byte [r8 + rdx]
    cmp al, '?'
    je .cu_sp
    cmp al, '#'
    je .cu_sp
    inc rdx
    jmp .cu_pe
.cu_sp:
    sub rdx, rcx
    lea rsi, [r8 + rcx]
    test rdx, rdx
    jnz .cu_sp2
    lea rsi, [rel s_slash]
    mov edx, 1
.cu_sp2:
    mov rdi, rbx
    push rdx
    call vm_arena_strdup
    pop rdx
    mov dword [rsp + 32 + VAL_TYPE], JVT_STR
    mov [rsp + 32 + VAL_DATA], rax
    mov [rsp + 32 + VAL_LEN], rdx
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_pathname]
    mov ecx, 8
    lea r8, [rsp + 32]
    call vm_hobj_set
    jmp .handled
.cu_no_orig:
    mov dword [rsp + 32 + VAL_TYPE], JVT_STR
    lea rax, [rel s_empty]
    mov [rsp + 32 + VAL_DATA], rax
    mov qword [rsp + 32 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_origin]
    mov ecx, 6
    lea r8, [rsp + 32]
    call vm_hobj_set
    jmp .handled

.c_domparser:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    mov dword [rsp + VAL_TYPE], JVT_NATIVE_FN
    mov qword [rsp + VAL_DATA], NFN_DOMPARSER_PARSE
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_parseFromString]
    mov ecx, 15
    mov r8, rsp
    call vm_hobj_set
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_docfrag:
    mov rdi, [rbx + VM_DOC]
    mov esi, NODE_FRAGMENT
    mov edx, TAG_UNKNOWN
    call dom_create_node
    test eax, eax
    js .handled
    mov dword [r13 + VAL_TYPE], JVT_NODE
    mov [r13 + VAL_DATA], rax
    jmp .handled

.c_image:
    mov rdi, [rbx + VM_DOC]
    mov esi, NODE_ELEMENT
    mov edx, TAG_IMG
    call dom_create_node
    test eax, eax
    js .handled
    mov dword [r13 + VAL_TYPE], JVT_NODE
    mov [r13 + VAL_DATA], rax
    jmp .handled

.c_audio:
    mov rdi, [rbx + VM_DOC]
    mov esi, NODE_ELEMENT
    mov edx, TAG_AUDIO
    call dom_create_node
    test eax, eax
    js .handled
    mov r14d, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .caud_ret
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [rbx + VM_DOC]
    mov esi, r14d
    lea rdx, [rel sv10_src]
    mov ecx, 3
    mov r8, [rsp]
    mov r9, [rsp + 8]
    call dom_set_attr
.caud_ret:
    mov dword [r13 + VAL_TYPE], JVT_NODE
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_generic_obj:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    jmp .handled

.c_textenc:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel sv10_utf8]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 5
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_encoding]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_encode]
    mov ecx, 6
    mov r8d, NFN_TEXTENC_ENCODE
    call es_set_nfn_prop
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_textdec:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel sv10_utf8]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 5
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_encoding]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_decode]
    mov ecx, 6
    mov r8d, NFN_TEXTDEC_DECODE
    call es_set_nfn_prop
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_eventtarget:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    mov rdi, rbx
    mov esi, r14d
    call _es_attach_event_target
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_mediasource:
    call mse_create
    mov r15d, eax               ; mse_id
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax               ; ms_hobj_id
    ; Record g_mse_hobjs[mse_id] = ms_hobj_id
    cmp r15d, 16
    jae .cms_no_slot
    lea rcx, [rel g_mse_hobjs]
    mov [rcx + r15 * 4], r14d
.cms_no_slot:
    mov dword [rsp + VAL_TYPE], JVT_INT
    movsxd rax, r15d
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_mse_id]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_set
    ; ms.readyState = "open"
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel s_open]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 4
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_readyState]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_set
    ; ms.sourceBuffers = []
    mov rdi, rbx
    mov esi, 4
    call vm_harr_new
    mov dword [rsp + VAL_TYPE], JVT_ARR
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_sourceBuffers]
    mov ecx, 13
    mov r8, rsp
    call vm_hobj_set
    ; Attach addSourceBuffer, endOfStream, and EventTarget methods
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_addSourceBuf]
    mov ecx, 15
    mov r8d, NFN_MSE_ADDSB
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_endOfStream]
    mov ecx, 11
    mov r8d, NFN_MSE_END
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    call _es_attach_event_target
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_resizeobs:
.c_interobs:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .cobs_m
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_cb]
    mov ecx, 4
    lea r8, [r12 + PF_ARGS]
    call vm_hobj_set
.cobs_m:
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_observe]
    mov ecx, 7
    mov r8d, NFN_OBS_OBSERVE
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_unobserve]
    mov ecx, 9
    mov r8d, NFN_NOOP
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_disconnect]
    mov ecx, 10
    mov r8d, NFN_NOOP
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_takeRecords]
    mov ecx, 11
    mov r8d, NFN_EMPTY_ARR
    call es_set_nfn_prop
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.c_structclone:
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    mov rdx, r13
    xor ecx, ecx
    call _es_structured_clone
    jmp .handled

.c_matchmedia:
    ; window.matchMedia(query) -> MediaQueryList { matches, media, addListener, removeListener, addEventListener, removeEventListener }
    xor eax, eax
    mov [rsp + 0], rax          ; q_ptr = 0
    mov [rsp + 8], rax          ; q_len = 0
    cmp qword [r12 + PF_ARGC], 1
    jb .cmm_eval
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 0]
    lea rcx, [rsp + 8]
    call val_to_str
.cmm_eval:
    xor r15d, r15d              ; matches = false
    cmp qword [rsp + 8], 0
    je .cmm_obj
    mov rdi, [rsp + 0]
    mov rsi, [rsp + 8]
    call css_eval_media
    mov r15d, eax
.cmm_obj:
    mov rdi, rbx
    call vm_hobj_new
    mov r14d, eax
    ; .matches = bool(r15d)
    mov dword [rsp + 16 + VAL_TYPE], JVT_BOOL
    mov [rsp + 16 + VAL_DATA], r15
    mov qword [rsp + 16 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_matches]
    mov ecx, 7
    lea r8, [rsp + 16]
    call vm_hobj_set
    ; .media = query string
    mov dword [rsp + 16 + VAL_TYPE], JVT_STR
    mov rax, [rsp + 0]
    mov [rsp + 16 + VAL_DATA], rax
    mov rax, [rsp + 8]
    mov [rsp + 16 + VAL_LEN], rax
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_mm_media]
    mov ecx, 5
    lea r8, [rsp + 16]
    call vm_hobj_set
    ; Listener methods -> NFN_NOOP
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_mm_addListener]
    mov ecx, 11
    mov r8d, NFN_NOOP
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_mm_remListener]
    mov ecx, 14
    mov r8d, NFN_NOOP
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_addEventListener]
    mov ecx, 16
    mov r8d, NFN_NOOP
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_mm_remEvListener]
    mov ecx, 19
    mov r8d, NFN_NOOP
    call es_set_nfn_prop
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.handled:
    mov eax, 1
.ret:
    add rsp, 80
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; es_exec_ns_method(rdi=vm, rsi=pf, rdx=out_val) -> eax = 1 handled, 0 not handled
; Handles Object.*, Array.*, String.*, Number.*, Symbol.*, Reflect.*,
; Promise.all/race/allSettled, Date.now, performance.now, console.*,
; history.*, sessionStorage.*, navigator.serviceWorker.*, caches.*, indexedDB.*,
; Math.* extras
; ============================================================================
es_exec_ns_method:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 128
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, [r12 + PF_MPTR]
    mov r15, [r12 + PF_MLEN]
    mov rax, [r12 + PF_OBJ + VAL_DATA]

    cmp rax, OBJ_OBJECT_NS
    je .ns_object
    cmp rax, OBJ_ARRAY_NS
    je .ns_array
    cmp rax, OBJ_STRING_CTOR
    je .ns_string
    cmp rax, OBJ_NUMBER_CTOR
    je .ns_number
    cmp rax, OBJ_SYMBOL_CTOR
    je .ns_symbol
    cmp rax, OBJ_REFLECT_NS
    je .ns_reflect
    cmp rax, OBJ_PROMISE_CTOR
    je .ns_promise
    cmp rax, OBJ_DATE_CTOR
    je .ns_date
    cmp rax, OBJ_PERF_NS
    je .ns_perf
    cmp rax, OBJ_CONSOLE
    je .ns_console
    cmp rax, OBJ_HISTORY_NS
    je .ns_history
    cmp rax, OBJ_SESSIONSTORAGE
    je .ns_sessionstorage
    cmp rax, OBJ_SERVICEWORKER
    je .ns_sw
    cmp rax, OBJ_CACHES_NS
    je .ns_caches
    cmp rax, OBJ_INDEXEDDB_NS
    je .ns_idb
    cmp rax, OBJ_MATH
    je .ns_math
    cmp rax, OBJ_NAVIGATOR_GPU
    je .ns_nav_gpu
    cmp rax, OBJ_CHROME_LOCAL
    je .ns_chrome_local
    cmp rax, OBJ_CHROME_DNR
    je .ns_chrome_dnr
    cmp rax, OBJ_CUSTOMELEMS
    je .ns_customelems
    cmp rax, OBJ_MEDIASOURCE_CTOR
    je .ns_mediasource
    cmp rax, OBJ_URL_CTOR
    je .ns_url
    cmp rax, OBJ_TRUSTEDTYPES
    je .ns_trustedtypes
    cmp rax, OBJ_ABORTSIG_CTOR
    je .ns_abortsig
    xor eax, eax
    jmp .ret

; --- Object.* ---
.ns_object:
    ; Object.is(a, b)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_is]
    mov ecx, 2
    call str_eq
    test eax, eax
    jz .o_values
    cmp qword [r12 + PF_ARGC], 0
    jne .ois_chk1
    mov eax, 1                  ; Object.is() === Object.is(undefined, undefined) -> true
    jmp .ois_ret
.ois_chk1:
    cmp qword [r12 + PF_ARGC], 1
    jne .ois_chk2
    xor eax, eax
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NULL
    jne .ois_ret
    cmp qword [r12 + PF_ARGS + VAL_DATA], 0
    sete al
    jmp .ois_ret
.ois_chk2:
    xor eax, eax
    ; Handle NaN === NaN -> true in Object.is!
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_FLOAT
    jne .ois_norm
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_FLOAT
    jne .ois_norm
    movsd xmm0, [r12 + PF_ARGS + VAL_DATA]
    ucomisd xmm0, xmm0
    jnp .ois_norm
    movsd xmm1, [r12 + PF_ARGS + VAL_SIZE + VAL_DATA]
    ucomisd xmm1, xmm1
    setp al
    movzx eax, al
    jmp .ois_ret
.ois_norm:
    lea rdi, [r12 + PF_ARGS]
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    call vm_val_strict_eq
.ois_ret:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled

.o_values:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_values]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .o_entries
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .handled
    mov [rsp + 64], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .handled
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    lea r8, [rbx + VM_OBJS_OFF + rcx]
    xor ecx, ecx
.ov_l:
    cmp ecx, [r8 + HOBJ_PROP_COUNT]
    jae .handled
    imul rax, rcx, PROP_SIZE
    mov r11, [r8 + HOBJ_PROPS_PTR]
    mov r9, [r11 + rax + PROP_KEY_PTR]
    mov r10, [r11 + rax + PROP_KEY_LEN]
    push rax
    mov rdi, r9
    mov rsi, r10
    call vm_is_internal_key
    test eax, eax
    pop rax
    jnz .ov_n
.ov_p:
    push rcx
    push r8
    mov r11, [r8 + HOBJ_PROPS_PTR]
    mov rdi, rbx
    mov esi, [rsp + 16 + 64]
    lea rdx, [r11 + rax + PROP_VAL]
    call vm_harr_push
    pop r8
    pop rcx
.ov_n:
    inc ecx
    jmp .ov_l

.o_entries:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_entries]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .o_fromEntries
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .handled
    mov [rsp + 64], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .handled
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    lea r8, [rbx + VM_OBJS_OFF + rcx]
    xor ecx, ecx
.oe_l:
    cmp ecx, [r8 + HOBJ_PROP_COUNT]
    jae .handled
    imul rax, rcx, PROP_SIZE
    mov r11, [r8 + HOBJ_PROPS_PTR]
    mov r9, [r11 + rax + PROP_KEY_PTR]
    mov r10, [r11 + rax + PROP_KEY_LEN]
    push rax
    mov rdi, r9
    mov rsi, r10
    call vm_is_internal_key
    test eax, eax
    pop rax
    jnz .oe_n
.oe_p:
    push rcx
    push r8
    push rax
    mov rdi, rbx
    mov esi, 2
    call vm_harr_new
    mov r11d, eax
    pop rax
    mov r8, [rsp]
    push r11
    push rax
    mov r10, [r8 + HOBJ_PROPS_PTR]
    mov dword [rsp + 32 + VAL_TYPE], JVT_STR
    mov r9, [r10 + rax + PROP_KEY_PTR]
    mov [rsp + 32 + VAL_DATA], r9
    mov r9, [r10 + rax + PROP_KEY_LEN]
    mov [rsp + 32 + VAL_LEN], r9
    mov rdi, rbx
    mov esi, r11d
    lea rdx, [rsp + 32]
    call vm_harr_push
    pop rax
    mov r11, [rsp]
    mov r8, [rsp + 8]
    mov r10, [r8 + HOBJ_PROPS_PTR]
    mov rdi, rbx
    mov esi, r11d
    lea rdx, [r10 + rax + PROP_VAL]
    call vm_harr_push
    pop r11
    mov dword [rsp + 16 + VAL_TYPE], JVT_ARR
    mov [rsp + 16 + VAL_DATA], r11
    mov rdi, rbx
    mov esi, [rsp + 16 + 64]
    lea rdx, [rsp + 16]
    call vm_harr_push
    pop r8
    pop rcx
.oe_n:
    inc ecx
    jmp .oe_l

.o_fromEntries:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_fromEntries]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .o_freeze
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov [rsp + 64], eax
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    jne .handled
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r8d, [r11 +  rax + HARR_LEN]
    pop r11
    xor ecx, ecx
.ofe_l:
    cmp ecx, r8d
    jae .handled
    push rcx
    push r8
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    mov edx, ecx
    lea rcx, [rsp + 16]
    call vm_harr_get
    cmp dword [rsp + 16 + VAL_TYPE], JVT_ARR
    jne .ofe_n
    mov r11d, [rsp + 16 + VAL_DATA]
    mov rdi, rbx
    mov esi, r11d
    xor edx, edx
    lea rcx, [rsp + 16 + 24]    ; key val
    push r11
    call vm_harr_get
    pop r11
    mov rdi, rbx
    mov esi, r11d
    mov edx, 1
    lea rcx, [rsp + 16 + 48]    ; val
    call vm_harr_get
    mov rdi, rbx
    lea rsi, [rsp + 16 + 24]
    lea rdx, [rsp + 16 + 72]
    lea rcx, [rsp + 16 + 80]
    call val_to_str
    mov rdi, rbx
    mov esi, [rsp + 16 + 64]
    mov rdx, [rsp + 16 + 72]
    mov rcx, [rsp + 16 + 80]
    lea r8, [rsp + 16 + 48]
    call vm_hobj_set
.ofe_n:
    pop r8
    pop rcx
    inc ecx
    jmp .ofe_l

.o_freeze:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_freeze]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .o_isfrozen
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, r13
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .handled
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_FROZEN
    jmp .handled

.o_isfrozen:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_isFrozen]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .o_seal
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .oif_r
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .oif_t
    mov ecx, [r12 + PF_ARGS + VAL_DATA]
    imul rdx, rcx, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rdx + HOBJ_FLAGS], OBJF_FROZEN
    setnz al
    jmp .oif_r
.oif_t:
    mov eax, 1
.oif_r:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled

.o_seal:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_seal]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .o_defprop
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, r13
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    jmp .handled

.o_defprop:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_defineProperty]
    mov ecx, 14
    call str_eq
    test eax, eax
    jnz .o_defprop_go
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_defineProperties]
    mov ecx, 16
    call str_eq
    test eax, eax
    jz .o_getdesc
    ; Object.defineProperties(obj, props)
    mov rdi, rbx
    mov esi, NFN_OBJ_DEFPROPS
    xor edx, edx
    lea rcx, [r12 + PF_ARGS]
    mov r8, [r12 + PF_ARGC]
    mov r9, r13
    call es_exec_v10_nfn
    jmp .handled
.o_defprop_go:
    ; Object.defineProperty(obj, key, desc)
    cmp qword [r12 + PF_ARGC], 3
    jb .handled
    mov rdi, r13
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    je .odp_have_id
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_FN
    jne .odp_chk_node
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    call vm_get_fn_obj
    mov [rsp + 64], eax
    jmp .odp_key
.odp_chk_node:
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NODE
    je .odp_node
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_OBJ
    je .odp_bobj
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    jne .handled
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .handled
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea rcx, [r11 +  rax]
    pop r11
    mov eax, [rcx + HARR_EXP_OBJ]
    test eax, eax
    jns .odp_arr_ok
    push rcx
    mov rdi, rbx
    call vm_hobj_new
    pop rcx
    test eax, eax
    js .handled
    mov [rcx + HARR_EXP_OBJ], eax
.odp_arr_ok:
    mov [rsp + 64], eax
    jmp .odp_key
.odp_node:
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    call vm_get_node_expando
    mov [rsp + 64], eax
    jmp .odp_key
.odp_bobj:
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    call vm_get_builtin_expando
    test eax, eax
    js .handled
    mov [rsp + 64], eax
    jmp .odp_key
.odp_have_id:
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    mov [rsp + 64], eax
.odp_key:
    cmp dword [r12 + PF_ARGS + VAL_SIZE*2 + VAL_TYPE], JVT_HOBJ
    jne .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp + 72]
    lea rcx, [rsp + 80]
    call val_to_str
    mov eax, [r12 + PF_ARGS + VAL_SIZE*2 + VAL_DATA]
    mov [rsp + 68], eax         ; desc_id
    ; Check for get or set in desc
    mov dword [rsp + 88], -1    ; get_fn
    mov dword [rsp + 92], -1    ; set_fn
    xor r14d, r14d              ; has_acc = 0
    mov rdi, rbx
    mov esi, [rsp + 68]
    lea rdx, [rel s_get]
    mov ecx, 3
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .odp_set
    cmp dword [rsp + VAL_TYPE], JVT_FN
    je .odp_get_fn
    cmp dword [rsp + VAL_TYPE], JVT_NATIVE_FN
    jne .odp_set
    mov eax, [rsp + VAL_DATA]
    or eax, ACC_NATIVE_BIT
    jmp .odp_get_st
.odp_get_fn:
    mov eax, [rsp + VAL_DATA]
.odp_get_st:
    mov [rsp + 88], eax
    mov r14d, 1
.odp_set:
    mov rdi, rbx
    mov esi, [rsp + 68]
    lea rdx, [rel s_set]
    mov ecx, 3
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .odp_chk_acc
    cmp dword [rsp + VAL_TYPE], JVT_FN
    je .odp_set_fn
    cmp dword [rsp + VAL_TYPE], JVT_NATIVE_FN
    jne .odp_chk_acc
    mov eax, [rsp + VAL_DATA]
    or eax, ACC_NATIVE_BIT
    jmp .odp_set_st
.odp_set_fn:
    mov eax, [rsp + VAL_DATA]
.odp_set_st:
    mov [rsp + 92], eax
    mov r14d, 1
.odp_chk_acc:
    test r14d, r14d
    jz .odp_val
    mov dword [rsp + VAL_TYPE], JVT_ACCESSOR
    mov eax, [rsp + 88]
    mov [rsp + VAL_DATA], eax
    mov eax, [rsp + 92]
    mov [rsp + VAL_DATA + 4], eax
    mov qword [rsp + VAL_LEN], 0
    jmp .odp_store
.odp_val:
    mov rdi, rsp
    call val_set_null
    mov rdi, rbx
    mov esi, [rsp + 68]
    lea rdx, [rel s_value]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_get
.odp_store:
    mov rdi, rbx
    mov esi, [rsp + 64]
    mov rdx, [rsp + 72]
    mov rcx, [rsp + 80]
    mov r8, rsp
    call vm_hobj_define
    jmp .handled

.o_getdesc:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_getOwnPropDescs]
    mov ecx, 25
    call str_eq
    test eax, eax
    jnz .o_getdescs
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_getOwnPropDesc]
    mov ecx, 24
    call str_eq
    test eax, eax
    jz .o_getproto
    cmp qword [r12 + PF_ARGC], 2
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp + 72]
    lea rcx, [rsp + 80]
    call val_to_str
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    mov rdx, [rsp + 72]
    mov rcx, [rsp + 80]
    mov r8, rsp
    call vm_hobj_get_raw
    test eax, eax
    jz .handled
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov [rsp + 64], eax
    cmp dword [rsp + VAL_TYPE], JVT_ACCESSOR
    je .ogd_acc
    mov rdi, rbx
    mov esi, [rsp + 64]
    lea rdx, [rel s_value]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + 24 + VAL_TYPE], JVT_BOOL
    mov qword [rsp + 24 + VAL_DATA], 1
    mov rdi, rbx
    mov esi, [rsp + 64]
    lea rdx, [rel s_writable]
    mov ecx, 8
    lea r8, [rsp + 24]
    call vm_hobj_set
    jmp .ogd_flags
.ogd_acc:
    mov eax, [rsp + VAL_DATA]
    test eax, eax
    js .ogd_s
    mov dword [rsp + 24 + VAL_TYPE], JVT_FN
    test eax, ACC_NATIVE_BIT
    jz .ogd_gfn
    and eax, 0x3FFFFFFF
    mov dword [rsp + 24 + VAL_TYPE], JVT_NATIVE_FN
.ogd_gfn:
    mov [rsp + 24 + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp + 64]
    lea rdx, [rel s_get]
    mov ecx, 3
    lea r8, [rsp + 24]
    call vm_hobj_set
.ogd_s:
    mov eax, [rsp + VAL_DATA + 4]
    test eax, eax
    js .ogd_flags
    mov dword [rsp + 24 + VAL_TYPE], JVT_FN
    test eax, ACC_NATIVE_BIT
    jz .ogd_sfn
    and eax, 0x3FFFFFFF
    mov dword [rsp + 24 + VAL_TYPE], JVT_NATIVE_FN
.ogd_sfn:
    mov [rsp + 24 + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp + 64]
    lea rdx, [rel s_set]
    mov ecx, 3
    lea r8, [rsp + 24]
    call vm_hobj_set
.ogd_flags:
    mov dword [rsp + 24 + VAL_TYPE], JVT_BOOL
    mov qword [rsp + 24 + VAL_DATA], 1
    mov rdi, rbx
    mov esi, [rsp + 64]
    lea rdx, [rel s_enumerable]
    mov ecx, 10
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov rdi, rbx
    mov esi, [rsp + 64]
    lea rdx, [rel s_configurable]
    mov ecx, 12
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 64]
    mov [r13 + VAL_DATA], rax
    jmp .handled

.o_getdescs:
    ; ES2017 Object.getOwnPropertyDescriptors(obj) -> { [k]: desc, ... }
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov [rsp + 64], eax         ; result HOBJ id
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .handled
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .handled
    mov [rsp + 68], eax         ; src obj_id
    xor ecx, ecx
.ogds_l:
    mov eax, [rsp + 68]
    imul rdx, rax, HOBJ_SIZE
    lea r8, [rbx + VM_OBJS_OFF + rdx]
    cmp ecx, [r8 + HOBJ_PROP_COUNT]
    jae .handled
    imul rax, rcx, PROP_SIZE
    mov r11, [r8 + HOBJ_PROPS_PTR]
    mov r9, [r11 + rax + PROP_KEY_PTR]
    mov r10, [r11 + rax + PROP_KEY_LEN]
    push rax
    mov rdi, r9
    mov rsi, r10
    call vm_is_internal_key
    test eax, eax
    pop rax
    jnz .ogds_n
.ogds_mk:
    mov [rsp + 72], r9          ; kp
    mov [rsp + 80], r10         ; kl
    mov [rsp + 88], ecx         ; loop idx
    mov rdi, rsp
    lea rsi, [r11 + rax + PROP_VAL]
    call val_copy
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov [rsp + 92], eax         ; desc_id
    cmp dword [rsp + VAL_TYPE], JVT_ACCESSOR
    je .ogds_acc
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_value]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + 24 + VAL_TYPE], JVT_BOOL
    mov qword [rsp + 24 + VAL_DATA], 1
    mov rdi, rbx
    mov esi, [rsp + 92]
    lea rdx, [rel s_writable]
    mov ecx, 8
    lea r8, [rsp + 24]
    call vm_hobj_set
    jmp .ogds_fl
.ogds_acc:
    mov eax, [rsp + VAL_DATA]
    test eax, eax
    js .ogds_as
    mov dword [rsp + 24 + VAL_TYPE], JVT_FN
    test eax, ACC_NATIVE_BIT
    jz .ogds_gfn
    and eax, 0x3FFFFFFF
    mov dword [rsp + 24 + VAL_TYPE], JVT_NATIVE_FN
.ogds_gfn:
    mov [rsp + 24 + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp + 92]
    lea rdx, [rel s_get]
    mov ecx, 3
    lea r8, [rsp + 24]
    call vm_hobj_set
.ogds_as:
    mov eax, [rsp + VAL_DATA + 4]
    test eax, eax
    js .ogds_fl
    mov dword [rsp + 24 + VAL_TYPE], JVT_FN
    test eax, ACC_NATIVE_BIT
    jz .ogds_sfn
    and eax, 0x3FFFFFFF
    mov dword [rsp + 24 + VAL_TYPE], JVT_NATIVE_FN
.ogds_sfn:
    mov [rsp + 24 + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp + 92]
    lea rdx, [rel s_set]
    mov ecx, 3
    lea r8, [rsp + 24]
    call vm_hobj_set
.ogds_fl:
    mov dword [rsp + 24 + VAL_TYPE], JVT_BOOL
    mov qword [rsp + 24 + VAL_DATA], 1
    mov rdi, rbx
    mov esi, [rsp + 92]
    lea rdx, [rel s_enumerable]
    mov ecx, 10
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov rdi, rbx
    mov esi, [rsp + 92]
    lea rdx, [rel s_configurable]
    mov ecx, 12
    lea r8, [rsp + 24]
    call vm_hobj_set
    ; res[key] = desc
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 92]
    mov [rsp + 24 + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp + 64]
    mov rdx, [rsp + 72]
    mov rcx, [rsp + 80]
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov ecx, [rsp + 88]
.ogds_n:
    inc ecx
    jmp .ogds_l

.o_getproto:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_getPrototypeOf]
    mov ecx, 14
    call str_eq
    test eax, eax
    jz .o_setproto
    mov rdi, r13
    call val_set_js_null
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .ogp_arr
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, r13
    call vm_hobj_get_raw
    test eax, eax
    jnz .handled
    mov eax, [rbx + VM_PROTO_OBJ]
    cmp esi, eax
    je .handled                 ; Object.prototype has null prototype
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    jmp .handled
.ogp_arr:
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    jne .ogp_fn
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_PROTO_ARR]
    mov [r13 + VAL_DATA], rax
    jmp .handled
.ogp_fn:
    mov eax, [r12 + PF_ARGS + VAL_TYPE]
    cmp eax, JVT_FN
    je .ogp_fnp
    cmp eax, JVT_NATIVE_FN
    je .ogp_fnp
    cmp eax, JVT_NODE
    je .ogp_nodep
    cmp eax, JVT_OBJ
    je .ogp_objp
    jmp .handled
.ogp_nodep:
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    call vm_get_node_expando
    test eax, eax
    js .ogp_node_def
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, r13
    call vm_hobj_get_raw
    test eax, eax
    jnz .handled
.ogp_node_def:
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_PROTO_NODE]
    mov [r13 + VAL_DATA], rax
    jmp .handled
.ogp_objp:
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_PROTO_OBJ]
    mov [r13 + VAL_DATA], rax
    jmp .handled
.ogp_fnp:
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_PROTO_FN]
    mov [r13 + VAL_DATA], rax
    jmp .handled

.o_setproto:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_setPrototypeOf]
    mov ecx, 14
    call str_eq
    test eax, eax
    jz .o_hasown
    cmp qword [r12 + PF_ARGC], 2
    jb .handled
    mov rdi, r13
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    je .osp_hobj
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NODE
    jne .handled
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    call vm_get_node_expando
    test eax, eax
    js .handled
    mov esi, eax
    jmp .osp_set
.osp_hobj:
    mov esi, [r12 + PF_ARGS + VAL_DATA]
.osp_set:
    mov rdi, rbx
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    lea r8, [r12 + PF_ARGS + VAL_SIZE]
    call vm_hobj_set
    jmp .handled

.o_hasown:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_hasOwn]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .o_getnames
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 2
    jb .oho_r
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .oho_r
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    call vm_hobj_has_own
.oho_r:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled

.o_getnames:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_isExtensible]
    mov ecx, 12
    call str_eq
    test eax, eax
    jz .o_getnames_real
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .oie_ret
    mov ecx, [r12 + PF_ARGS + VAL_TYPE]
    cmp ecx, JVT_HOBJ
    je .oie_hobj
    cmp ecx, JVT_ARR
    je .oie_t
    cmp ecx, JVT_FN
    je .oie_t
    cmp ecx, JVT_NATIVE_FN
    je .oie_t
    cmp ecx, JVT_OBJ
    je .oie_t
    jmp .oie_ret
.oie_hobj:
    mov ecx, [r12 + PF_ARGS + VAL_DATA]
    imul rdx, rcx, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rdx + HOBJ_FLAGS], OBJF_FROZEN
    setz al
    movzx eax, al
    jmp .oie_ret
.oie_t:
    mov eax, 1
.oie_ret:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled

.o_getnames_real:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_getOwnPropNames]
    mov ecx, 19
    call str_eq
    test eax, eax
    jz .miss
    ; Delegate to keys logic
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 64], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .handled
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    lea r8, [rbx + VM_OBJS_OFF + rcx]
    xor ecx, ecx
.ogn_l:
    cmp ecx, [r8 + HOBJ_PROP_COUNT]
    jae .handled
    imul rax, rcx, PROP_SIZE
    mov r11, [r8 + HOBJ_PROPS_PTR]
    mov r9, [r11 + rax + PROP_KEY_PTR]
    mov r10, [r11 + rax + PROP_KEY_LEN]
    mov rdi, r9
    mov rsi, r10
    call vm_is_internal_key
    test eax, eax
    jnz .ogn_n
.ogn_p:
    push rcx
    push r8
    mov dword [rsp + 16 + VAL_TYPE], JVT_STR
    mov [rsp + 16 + VAL_DATA], r9
    mov [rsp + 16 + VAL_LEN], r10
    mov rdi, rbx
    mov esi, [rsp + 16 + 64]
    lea rdx, [rsp + 16]
    call vm_harr_push
    pop r8
    pop rcx
.ogn_n:
    inc ecx
    jmp .ogn_l

; --- Array.from / Array.of ---
.ns_array:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_from]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .na_of
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .handled
    mov [rsp + 64], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov eax, [r12 + PF_ARGS + VAL_TYPE]
    cmp eax, JVT_ARR
    je .af_arr
    cmp eax, JVT_STR
    je .af_str
    cmp eax, JVT_HOBJ
    je .af_hobj
    jmp .handled
.af_arr:
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r8d, [r11 +  rax + HARR_LEN]
    pop r11
    xor ecx, ecx
.afa_l:
    cmp ecx, r8d
    jae .handled
    push rcx
    push r8
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    mov edx, ecx
    lea rcx, [rsp + 16]
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 16 + 64]
    lea rdx, [rsp + 16]
    call vm_harr_push
    pop r8
    pop rcx
    inc ecx
    jmp .afa_l
.af_str:
    mov r8, [r12 + PF_ARGS + VAL_DATA]
    mov r9, [r12 + PF_ARGS + VAL_LEN]
    xor r10, r10
.afs_l:
    cmp r10, r9
    jae .handled
    push r8
    push r9
    push r10
    mov rdi, rbx
    lea rsi, [r8 + r10]
    mov edx, 1
    call vm_arena_strdup
    mov dword [rsp + 24 + VAL_TYPE], JVT_STR
    mov [rsp + 24 + VAL_DATA], rax
    mov qword [rsp + 24 + VAL_LEN], 1
    mov rdi, rbx
    mov esi, [rsp + 24 + 64]
    lea rdx, [rsp + 24]
    call vm_harr_push
    pop r10
    pop r9
    pop r8
    inc r10
    jmp .afs_l
.af_hobj:
    ; Set or array-like {length: N, 0: ..., 1: ...}
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_SET
    jz .af_arrlike
    mov r14d, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA] ; backing arr
    shl r14, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r8d, [r11 +  r14 + HARR_LEN]
    pop r11
    shr r14, 5
    xor ecx, ecx
.afset_l:
    cmp ecx, r8d
    jae .handled
    push rcx
    push r8
    mov rdi, rbx
    mov esi, r14d
    mov edx, ecx
    lea rcx, [rsp + 16]
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 16 + 64]
    lea rdx, [rsp + 16]
    call vm_harr_push
    pop r8
    pop rcx
    inc ecx
    jmp .afset_l
.af_arrlike:
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    lea rdx, [rel s_length]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .handled
    mov rdi, rsp
    call val_to_int
    mov r8, rax
    xor ecx, ecx
.afal_l:
    cmp rcx, r8
    jae .handled
    push rcx
    push r8
    mov rdi, rcx
    lea rsi, [rsp + 16 + 96]
    call i64_to_dec
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    lea rdx, [rsp + 16 + 96]
    mov rcx, rax
    lea r8, [rsp + 16]
    call vm_hobj_get
    mov rdi, rbx
    mov esi, [rsp + 16 + 64]
    lea rdx, [rsp + 16]
    call vm_harr_push
    pop r8
    pop rcx
    inc rcx
    jmp .afal_l

.na_of:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_of]
    mov ecx, 2
    call str_eq
    test eax, eax
    jz .miss
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 64], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    xor ecx, ecx
.naof_l:
    cmp rcx, [r12 + PF_ARGC]
    jae .handled
    push rcx
    imul rax, rcx, VAL_SIZE
    mov rdi, rbx
    mov esi, [rsp + 8 + 64]
    lea rdx, [r12 + PF_ARGS + rax]
    call vm_harr_push
    pop rcx
    inc rcx
    jmp .naof_l

; --- String.fromCharCode / fromCodePoint ---
.ns_string:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_fromCharCode]
    mov ecx, 12
    call str_eq
    test eax, eax
    jnz .sfcc
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_fromCodePoint]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .miss
.sfcc:
    mov rsi, [r12 + PF_ARGC]
    inc rsi
    mov rdi, rbx
    call vm_arena_alloc
    test rax, rax
    jz .handled
    mov r14, rax
    xor ecx, ecx
.sfcc_l:
    cmp rcx, [r12 + PF_ARGC]
    jae .sfcc_d
    push rcx
    imul rax, rcx, VAL_SIZE
    lea rdi, [r12 + PF_ARGS + rax]
    call val_to_int
    pop rcx
    mov [r14 + rcx], al
    inc rcx
    jmp .sfcc_l
.sfcc_d:
    mov byte [r14 + rcx], 0
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], r14
    mov [r13 + VAL_LEN], rcx
    jmp .handled

; --- Number.* ---
.ns_number:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_isNaN]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .nn_fin
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .nn_b
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_FLOAT
    jne .nn_b
    movsd xmm0, [r12 + PF_ARGS + VAL_DATA]
    ucomisd xmm0, xmm0
    setp al
    jmp .nn_b
.nn_fin:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_isFinite]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .nn_int
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .nn_b
    mov ecx, [r12 + PF_ARGS + VAL_TYPE]
    cmp ecx, JVT_INT
    je .nn_b1
    cmp ecx, JVT_FLOAT
    jne .nn_b
    mov rax, [r12 + PF_ARGS + VAL_DATA]
    shr rax, 52
    and eax, 0x7FF
    cmp eax, 0x7FF
    setne al
    movzx eax, al
    jmp .nn_b
.nn_int:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_isInteger]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .nn_safe_int
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .nn_b
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_INT
    je .nn_b1
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_FLOAT
    jne .nn_b
    movsd xmm0, [r12 + PF_ARGS + VAL_DATA]
    ucomisd xmm0, xmm0
    jp .nn_b
    cvttsd2si rcx, xmm0
    cvtsi2sd xmm1, rcx
    ucomisd xmm0, xmm1
    sete al
    movzx eax, al
    jmp .nn_b
.nn_safe_int:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_isSafeInteger]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .nn_pi
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .nn_b
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_INT
    jne .nn_si_flt
    mov rcx, [r12 + PF_ARGS + VAL_DATA]
    jmp .nn_si_rng
.nn_si_flt:
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_FLOAT
    jne .nn_b
    movsd xmm0, [r12 + PF_ARGS + VAL_DATA]
    ucomisd xmm0, xmm0
    jp .nn_b
    cvttsd2si rcx, xmm0
    cvtsi2sd xmm1, rcx
    ucomisd xmm0, xmm1
    jne .nn_b
.nn_si_rng:
    mov rdx, 9007199254740991
    cmp rcx, rdx
    jg .nn_b
    neg rdx
    cmp rcx, rdx
    jl .nn_b
    jmp .nn_b1
.nn_pi:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_parseInt]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .nn_pf
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .nn_pi_s
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
.nn_pi_s:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .handled
.nn_pf:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_parseFloat]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .miss
    xorpd xmm0, xmm0
    cmp qword [r12 + PF_ARGC], 1
    jb .nn_pf_s
    lea rdi, [r12 + PF_ARGS]
    call val_to_f64
.nn_pf_s:
    mov dword [r13 + VAL_TYPE], JVT_FLOAT
    movsd [r13 + VAL_DATA], xmm0
    jmp .handled
.nn_b1:
    mov eax, 1
.nn_b:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled

; --- Symbol.for / Symbol.keyFor ---
.ns_symbol:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_for]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .ns_keyfor
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    ; Search existing registered symbols
    xor r14d, r14d
.sf_l:
    cmp r14d, [rbx + VM_SYM_COUNT]
    jae .sf_new
    imul rcx, r14, SYM_SIZE
    lea r8, [rbx + VM_SYMS_OFF + rcx]
    cmp dword [r8 + SYM_IS_REG], 0
    je .sf_n
    mov rax, [rsp + 8]
    cmp [r8 + SYM_DESC_LEN], rax
    jne .sf_n
    mov rdi, [r8 + SYM_DESC_PTR]
    mov rsi, rax
    mov rdx, [rsp]
    mov rcx, rax
    call str_eq
    test eax, eax
    jnz .sf_hit
.sf_n:
    inc r14d
    jmp .sf_l
.sf_new:
    mov r14d, [rbx + VM_SYM_COUNT]
    cmp r14d, VM_MAX_SYMS
    jae .handled
    inc dword [rbx + VM_SYM_COUNT]
    imul rcx, r14, SYM_SIZE
    lea r8, [rbx + VM_SYMS_OFF + rcx]
    mov rax, [rsp]
    mov [r8 + SYM_DESC_PTR], rax
    mov rax, [rsp + 8]
    mov [r8 + SYM_DESC_LEN], rax
    mov dword [r8 + SYM_IS_REG], 1
.sf_hit:
    inc r14d
    mov dword [r13 + VAL_TYPE], JVT_SYMBOL
    mov [r13 + VAL_DATA], r14
    jmp .handled

.ns_keyfor:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_keyFor]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .miss
    cmp qword [r12 + PF_ARGC], 1
    jb .nkf_terr
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_SYMBOL
    je .nkf_sym
.nkf_terr:
    mov rdi, rbx
    mov esi, OBJ_TYPEERROR_CTOR
    lea rdx, [rel s_err_not_obj]
    mov ecx, 25
    call es_throw_err
    jmp .handled
.nkf_sym:
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    test eax, eax
    jz .handled
    dec eax
    cmp eax, [rbx + VM_SYM_COUNT]
    jae .handled
    imul rcx, rax, SYM_SIZE
    lea r8, [rbx + VM_SYMS_OFF + rcx]
    cmp dword [r8 + SYM_IS_REG], 0
    je .handled
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov rax, [r8 + SYM_DESC_PTR]
    mov [r13 + VAL_DATA], rax
    mov rax, [r8 + SYM_DESC_LEN]
    mov [r13 + VAL_LEN], rax
    jmp .handled

; --- Reflect.* ---
.ns_reflect:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_get]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .rf_set
    cmp qword [r12 + PF_ARGC], 2
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    mov r8, r13
    call vm_hobj_get
    jmp .handled
.rf_set:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_set]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .rf_has
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 3
    jb .rf_b
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .rf_b
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    ; Check Proxy set trap so booleanTrapResult == false returns false!
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .rf_b_false
    imul rcx, rax, HOBJ_SIZE
    lea r14, [rbx + VM_OBJS_OFF + rcx]
    test dword [r14 + HOBJ_FLAGS], OBJF_PROXY
    jz .rf_set_plain
    mov esi, [r14 + HOBJ_EXTRA2]
    cmp esi, VM_MAX_OBJS
    jae .rf_set_plain
    mov rdi, rbx
    lea rdx, [rel s_set]
    mov ecx, 3
    lea r8, [rsp + 16]
    call vm_hobj_get_raw
    test eax, eax
    jz .rf_set_pfwd
    ; Call handler.set(target, prop, value, receiver) with this = handler!
    sub rsp, 160
    mov dword [rsp + 0 + VAL_TYPE], JVT_HOBJ
    mov rax, [r14 + HOBJ_EXTRA]
    mov [rsp + 0 + VAL_DATA], rax
    mov dword [rsp + 24 + VAL_TYPE], JVT_STR
    mov rax, [rsp + 160 + 0]
    mov [rsp + 24 + VAL_DATA], rax
    mov rax, [rsp + 160 + 8]
    mov [rsp + 24 + VAL_LEN], rax
    lea rdi, [rsp + 48]
    lea rsi, [r12 + PF_ARGS + VAL_SIZE*2]
    call val_copy
    lea rdi, [rsp + 72]
    lea rsi, [r12 + PF_ARGS]
    cmp qword [r12 + PF_ARGC], 4
    jb .rfs_recv
    lea rsi, [r12 + PF_ARGS + VAL_SIZE*3]
.rfs_recv:
    call val_copy
    ; this = handler at [rsp + 96]
    mov dword [rsp + 96 + VAL_TYPE], JVT_HOBJ
    mov rax, [r14 + HOBJ_EXTRA2]
    mov [rsp + 96 + VAL_DATA], rax
    mov qword [rsp + 96 + VAL_LEN], 0
    mov rdi, rbx
    lea rsi, [rsp + 160 + 16]
    lea rdx, [rsp + 96]
    mov rcx, rsp
    mov r8d, 4
    lea r9, [rsp + 120]
    call js_call_val
    lea rdi, [rsp + 120]
    call val_is_truthy
    add rsp, 160
    jmp .rf_b
.rf_set_pfwd:
    mov rdi, rbx
    mov esi, [r14 + HOBJ_EXTRA]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    lea r8, [r12 + PF_ARGS + VAL_SIZE*2]
    call vm_hobj_set
    test eax, eax
    setz al
    movzx eax, al
    jmp .rf_b
.rf_b_false:
    xor eax, eax
    jmp .rf_b
.rf_set_plain:
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    lea r8, [r12 + PF_ARGS + VAL_SIZE*2]
    call vm_hobj_set
    test eax, eax
    setz al
    movzx eax, al
    jmp .rf_b
.rf_has:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_has]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .rf_del
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 2
    jb .rf_b
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .rf_b
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    lea r8, [rsp + 16]
    call vm_hobj_get
    jmp .rf_b
.rf_del:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_deleteProperty]
    mov ecx, 14
    call str_eq
    test eax, eax
    jz .rf_apply
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 2
    jb .rf_b
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .rf_b
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    call vm_hobj_delete
    mov eax, 1
    jmp .rf_b
.rf_apply:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_apply]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .rf_construct
    cmp qword [r12 + PF_ARGC], 3
    jb .handled
    ; Reflect.apply(target, thisArg, argsList)
    mov r8d, 0
    xor r9, r9
    cmp dword [r12 + PF_ARGS + VAL_SIZE*2 + VAL_TYPE], JVT_ARR
    jne .rfa_go
    mov eax, [r12 + PF_ARGS + VAL_SIZE*2 + VAL_DATA]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r8d, [r11 +  rax + HARR_LEN]
    pop r11
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r9, [r11 +  rax + HARR_DATA]
    pop r11
.rfa_go:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [r12 + PF_ARGS + VAL_SIZE]
    mov rcx, r9
    mov r9, r13
    call js_call_val
    jmp .handled
.rf_construct:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_construct]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .rf_own
    cmp qword [r12 + PF_ARGC], 2
    jb .handled
    ; Reflect.construct(Target, argsList[, newTarget])
    sub rsp, 128                ; [rsp..23]=inst_val, [rsp+24..47]=proto/ctor, [rsp+48..71]=ret_val, [rsp+72..95]=saved_this
                                ; [rsp+96]=inst_id, [rsp+100]=saved_ctor, [rsp+104]=saved_nt, [rsp+108]=owner_cls
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .rfc_end
    mov [rsp + 96], eax
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    ; Determine newTarget = (argc >= 3 ? args[2] : args[0]) -> read newTarget.prototype
    lea r14, [r12 + PF_ARGS]
    cmp qword [r12 + PF_ARGC], 3
    jb .rfc_nt_ready
    lea r14, [r12 + PF_ARGS + VAL_SIZE*2]
.rfc_nt_ready:
    mov eax, [r14 + VAL_TYPE]
    cmp eax, JVT_HOBJ
    je .rfc_nt_h
    cmp eax, JVT_FN
    jne .rfc_call_tgt
    mov rdi, rbx
    mov esi, [r14 + VAL_DATA]
    call vm_get_fn_obj
    test eax, eax
    js .rfc_call_tgt
    jmp .rfc_nt_gp
.rfc_nt_h:
    mov eax, [r14 + VAL_DATA]
.rfc_nt_gp:
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_prototype]
    mov ecx, 9
    lea r8, [rsp + 24]
    call vm_hobj_get
    test eax, eax
    jz .rfc_call_tgt
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    jne .rfc_call_tgt
    mov rdi, rbx
    mov esi, [rsp + 96]
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    lea r8, [rsp + 24]
    call vm_hobj_define
.rfc_call_tgt:
    ; Resolve Target constructor function (JVT_FN or JVT_HOBJ class __ctor__ walking __super__)
    mov dword [rsp + 108], -1
    mov eax, [r12 + PF_ARGS + VAL_TYPE]
    cmp eax, JVT_FN
    je .rfc_tgt_fn
    cmp eax, JVT_HOBJ
    jne .rfc_ret_inst
    mov ecx, [r12 + PF_ARGS + VAL_DATA]
    mov r9d, 32
.rfc_walk:
    push rcx
    push r9
    mov rdi, rbx
    mov esi, ecx
    lea rdx, [rel s_dunder_ctor_es]
    mov ecx, 8
    lea r8, [rsp + 16 + 24]
    call vm_hobj_get_raw
    pop r9
    pop rcx
    test eax, eax
    jnz .rfc_got_ctor
    dec r9d
    jz .rfc_ret_inst
    push r9
    mov rdi, rbx
    mov esi, ecx
    lea rdx, [rel s_dunder_super_es]
    mov ecx, 9
    lea r8, [rsp + 8 + 24]
    call vm_hobj_get_raw
    pop r9
    test eax, eax
    jz .rfc_ret_inst
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    jne .rfc_ret_inst
    mov ecx, [rsp + 24 + VAL_DATA]
    jmp .rfc_walk
.rfc_got_ctor:
    cmp dword [rsp + 24 + VAL_TYPE], JVT_FN
    jne .rfc_ret_inst
    mov [rsp + 108], ecx        ; owning class for VM_CUR_CTOR
    jmp .rfc_invoke
.rfc_tgt_fn:
    lea rdi, [rsp + 24]
    lea rsi, [r12 + PF_ARGS]
    call val_copy
.rfc_invoke:
    ; Save VM_THIS_VAL, VM_CUR_CTOR, VM_NEW_TARGET
    lea rdi, [rsp + 72]
    lea rsi, [rbx + VM_THIS_VAL]
    call val_copy
    mov eax, [rbx + VM_CUR_CTOR]
    mov [rsp + 100], eax
    mov eax, [rbx + VM_NEW_TARGET]
    mov [rsp + 104], eax
    mov eax, [rsp + 108]
    mov [rbx + VM_CUR_CTOR], eax
    cmp dword [r14 + VAL_TYPE], JVT_HOBJ
    jne .rfc_nt_clear
    mov eax, [r14 + VAL_DATA]
    mov [rbx + VM_NEW_TARGET], eax
    jmp .rfc_unpack
.rfc_nt_clear:
    mov dword [rbx + VM_NEW_TARGET], -1
.rfc_unpack:
    xor r8d, r8d
    xor rcx, rcx
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_ARR
    jne .rfc_go
    mov eax, [r12 + PF_ARGS + VAL_SIZE + VAL_DATA]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r8d, [r11 +  rax + HARR_LEN]
    pop r11
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov rcx, [r11 +  rax + HARR_DATA]
    pop r11
.rfc_go:
    mov rdi, rbx
    lea rsi, [rsp + 24]         ; ctor fn val
    mov rdx, rsp                ; this = inst
    lea r9, [rsp + 48]          ; ret_val
    call js_call_val
    ; Restore VM_THIS_VAL, VM_CUR_CTOR, VM_NEW_TARGET
    lea rdi, [rbx + VM_THIS_VAL]
    lea rsi, [rsp + 72]
    call val_copy
    mov eax, [rsp + 100]
    mov [rbx + VM_CUR_CTOR], eax
    mov eax, [rsp + 104]
    mov [rbx + VM_NEW_TARGET], eax
    ; If ctor returned an object/node/arr/fn, return it; else return inst!
    mov eax, [rsp + 48 + VAL_TYPE]
    cmp eax, JVT_HOBJ
    je .rfc_ret_v
    cmp eax, JVT_NODE
    je .rfc_ret_v
    cmp eax, JVT_ARR
    je .rfc_ret_v
    cmp eax, JVT_FN
    jne .rfc_ret_inst
.rfc_ret_v:
    mov rdi, r13
    lea rsi, [rsp + 48]
    call val_copy
    jmp .rfc_end
.rfc_ret_inst:
    mov rdi, r13
    mov rsi, rsp
    call val_copy
.rfc_end:
    add rsp, 128
    jmp .handled
.rf_own:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_ownKeys]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .miss
    jmp .o_getnames
.rf_b:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled

; --- Promise.all / Promise.race / Promise.allSettled ---
.ns_promise:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_all]
    mov ecx, 3
    call str_eq
    test eax, eax
    jnz .prom_all
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_race]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .prom_race
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_allSettled]
    mov ecx, 10
    call str_eq
    test eax, eax
    jnz .prom_allsettled
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel sv10_any]
    mov ecx, 3
    call str_eq
    test eax, eax
    jnz .prom_any
    jmp .miss

.prom_allsettled:
    ; Promise.allSettled(arr) -> [{ status: "fulfilled", value } | { status: "rejected", reason }]
    mov rdi, rbx
    call vm_drain_microtasks
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 64], eax
    cmp qword [r12 + PF_ARGC], 1
    jb .pa_wrap
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    jne .pa_wrap
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r14d, [r11 +  rax + HARR_LEN]
    pop r11
    xor r15d, r15d
.pas_l:
    cmp r15d, r14d
    jae .pa_wrap
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    mov edx, r15d
    mov rcx, rsp
    call vm_harr_get
    mov dword [rsp + 72], 0     ; is_rej = 0
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    jne .pas_mk
    mov eax, [rsp + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    mov edx, [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS]
    test edx, OBJF_PROMISE
    jz .pas_mk
    test edx, OBJF_REJECTED
    jnz .pas_is_rej
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_pv_key_es]
    mov ecx, 3
    mov r8, rsp
    call vm_hobj_get
    jmp .pas_mk
.pas_is_rej:
    mov dword [rsp + 72], 1
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_dunder_err_es]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_get
.pas_mk:
    mov rdi, rbx
    call vm_hobj_new
    mov [rsp + 68], eax
    cmp dword [rsp + 72], 0
    jne .pas_set_rej
    mov dword [rsp + 24 + VAL_TYPE], JVT_STR
    lea rax, [rel sv10_fulfilled]
    mov [rsp + 24 + VAL_DATA], rax
    mov qword [rsp + 24 + VAL_LEN], 9
    mov rdi, rbx
    mov esi, [rsp + 68]
    lea rdx, [rel s_status]
    mov ecx, 6
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov rdi, rbx
    mov esi, [rsp + 68]
    lea rdx, [rel s_value]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_set
    jmp .pas_push
.pas_set_rej:
    mov dword [rsp + 24 + VAL_TYPE], JVT_STR
    lea rax, [rel sv10_rejected]
    mov [rsp + 24 + VAL_DATA], rax
    mov qword [rsp + 24 + VAL_LEN], 8
    mov rdi, rbx
    mov esi, [rsp + 68]
    lea rdx, [rel s_status]
    mov ecx, 6
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov rdi, rbx
    mov esi, [rsp + 68]
    lea rdx, [rel sv10_reason]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set
.pas_push:
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 68]
    mov [rsp + 24 + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp + 64]
    lea rdx, [rsp + 24]
    call vm_harr_push
    inc r15d
    jmp .pas_l

.prom_any:
    ; Promise.any(arr): resolves with first fulfilled promise/value, else rejects!
    mov rdi, rbx
    call vm_drain_microtasks
    cmp qword [r12 + PF_ARGC], 1
    jb .pany_rej
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    jne .pany_rej
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r14d, [r11 +  rax + HARR_LEN]
    pop r11
    xor r15d, r15d
.pany_l:
    cmp r15d, r14d
    jae .pany_rej
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    mov edx, r15d
    mov rcx, rsp
    call vm_harr_get
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    jne .pany_ok
    mov eax, [rsp + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    mov edx, [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS]
    test edx, OBJF_PROMISE
    jz .pany_ok
    test edx, OBJF_REJECTED
    jnz .pany_n
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_pv_key_es]
    mov ecx, 3
    mov r8, rsp
    call vm_hobj_get
.pany_ok:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_wrap
    jmp .handled
.pany_n:
    inc r15d
    jmp .pany_l
.pany_rej:
    mov rdi, rsp
    call val_set_null
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_make_rejected
    jmp .handled

.prom_all:
    mov rdi, rbx
    call vm_drain_microtasks
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 64], eax
    cmp qword [r12 + PF_ARGC], 1
    jb .pa_wrap
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    jne .pa_wrap
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r14d, [r11 +  rax + HARR_LEN]
    pop r11
    xor r15d, r15d
.pa_l:
    cmp r15d, r14d
    jae .pa_wrap
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    mov edx, r15d
    mov rcx, rsp
    call vm_harr_get
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    jne .pa_push
    mov eax, [rsp + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    mov edx, [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS]
    test edx, OBJF_PROMISE
    jz .pa_push
    test edx, OBJF_REJECTED
    jnz .pa_rej
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_pv_key_es]
    mov ecx, 3
    mov r8, rsp
    call vm_hobj_get
.pa_push:
    mov rdi, rbx
    mov esi, [rsp + 64]
    mov rdx, rsp
    call vm_harr_push
    inc r15d
    jmp .pa_l
.pa_rej:
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_dunder_err_es]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_get
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_make_rejected
    jmp .handled
.pa_wrap:
    mov dword [rsp + VAL_TYPE], JVT_ARR
    mov eax, [rsp + 64]
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_wrap
    jmp .handled

.prom_race:
    mov rdi, rbx
    call vm_drain_microtasks
    mov rdi, rsp
    call val_set_null
    cmp qword [r12 + PF_ARGC], 1
    jb .pr_w
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    jne .pr_w
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    xor edx, edx
    mov rcx, rsp
    call vm_harr_get
.pr_w:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_wrap
    jmp .handled

; --- Date.now() / performance.now() ---
.ns_date:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_now]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .ns_date_parse
    call sys_now_us
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov rcx, 1767225600000
    add rax, rcx
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .handled
.ns_date_parse:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_parse]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .miss
    cmp qword [r12 + PF_ARGC], 1
    jb .miss
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call es_parse_iso_date
    test edx, edx
    jz .ns_dp_nan
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .handled
.ns_dp_nan:
    mov dword [r13 + VAL_TYPE], JVT_FLOAT
    mov rax, 0x7FF8000000000000
    mov [r13 + VAL_DATA], rax
    jmp .handled

.ns_perf:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_now]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .miss
    call sys_now_us
    cvtsi2sd xmm0, rax
    divsd xmm0, [rel es_f64_1000]
    mov dword [r13 + VAL_TYPE], JVT_FLOAT
    movsd [r13 + VAL_DATA], xmm0
    jmp .handled

; --- console.warn / error / info / debug ---
.ns_console:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_warn]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .nc_print
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_error]
    mov ecx, 5
    call str_eq
    test eax, eax
    jnz .nc_print
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_info]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .nc_print
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_debug]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .miss
.nc_print:
    xor r14d, r14d
.nc_l:
    cmp r14, [r12 + PF_ARGC]
    jae .nc_nl
    test r14d, r14d
    jz .nc_ns
    mov edi, STDERR_FD
    lea rsi, [rel s_sp]
    mov edx, 1
    call sys_write_all
.nc_ns:
    imul rax, r14, VAL_SIZE
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + rax]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov edi, STDERR_FD
    mov rsi, [rsp]
    mov rdx, [rsp + 8]
    call sys_write_all
    inc r14d
    jmp .nc_l
.nc_nl:
    mov edi, STDERR_FD
    lea rsi, [rel s_nl]
    mov edx, 1
    call sys_write_all
    jmp .handled

; --- history.pushState / replaceState / back / forward ---
.ns_history:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_pushState]
    mov ecx, 9
    call str_eq
    test eax, eax
    jnz .nh_push
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_replaceState]
    mov ecx, 12
    call str_eq
    test eax, eax
    jnz .nh_repl
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_back]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .handled
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_forward]
    mov ecx, 7
    call str_eq
    test eax, eax
    jnz .handled
    jmp .miss
.nh_push:
    inc dword [rel g_hist_len]
.nh_repl:
    ; arg0 = state, arg2 = url (optional)
    cmp qword [r12 + PF_ARGC], 1
    jb .nh_url
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    mov rdx, rsp
    call json_stringify_val
    cmp dword [rsp + VAL_TYPE], JVT_STR
    jne .nh_url
    mov rdx, [rsp + VAL_LEN]
    cmp rdx, 511
    jbe .nh_sl
    mov rdx, 511
.nh_sl:
    mov [rel g_hist_state_len], edx
    lea rdi, [rel g_hist_state_str]
    mov rsi, [rsp + VAL_DATA]
    push rdx
    call mem_copy
    pop rdx
    lea rax, [rel g_hist_state_str]
    mov byte [rax + rdx], 0
.nh_url:
    cmp qword [r12 + PF_ARGC], 3
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_SIZE*2 + VAL_TYPE], JVT_NULL
    je .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE*2]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [r12 + PF_SCRATCH]
    mov ecx, 1020
    mov r8, rbx
    call es_resolve_href
    mov dword [rel g_loc_synced], 1
    test rax, rax
    jle .nh_raw
    mov [rel g_loc_href_len], eax
    lea rdi, [rel g_loc_href]
    lea rsi, [r12 + PF_SCRATCH]
    mov rdx, rax
    push rax
    call mem_copy
    pop rax
    lea rcx, [rel g_loc_href]
    mov byte [rcx + rax], 0
    jmp .handled
.nh_raw:
    mov rdx, [rsp + 8]
    cmp rdx, 1020
    jbe .nh_rl
    mov rdx, 1020
.nh_rl:
    mov [rel g_loc_href_len], edx
    lea rdi, [rel g_loc_href]
    mov rsi, [rsp]
    push rdx
    call mem_copy
    pop rdx
    lea rcx, [rel g_loc_href]
    mov byte [rcx + rdx], 0
    jmp .handled

; --- sessionStorage ---
.ns_sessionstorage:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_clear]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .ss_get
    lea rdi, [rel g_session_storage]
    mov esi, SS_MAX_ENTRIES * SS_ENTRY_SIZE
    call mem_zero
    jmp .handled
.ss_get:
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_getItem]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .ss_set
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call .ss_find
    test rax, rax
    jz .ss_null
    mov rdi, rbx
    lea rsi, [rax + SS_VAL]
    mov edx, [rax + SS_VAL_LEN]
    push rdx
    call vm_arena_strdup
    pop rcx
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], rcx
    jmp .handled
.ss_null:
    mov rdi, r13
    call val_set_js_null
    jmp .handled
.ss_set:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_setItem]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .ss_rem
    cmp qword [r12 + PF_ARGC], 2
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp + 16]
    lea rcx, [rsp + 24]
    call val_to_str
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call .ss_find
    test rax, rax
    jnz .ss_upd
    ; Claim free slot
    xor ecx, ecx
    lea r8, [rel g_session_storage]
.ss_fl:
    cmp ecx, SS_MAX_ENTRIES
    jae .handled
    imul rdx, rcx, SS_ENTRY_SIZE
    cmp dword [r8 + rdx + SS_ACTIVE], 0
    je .ss_fc
    inc ecx
    jmp .ss_fl
.ss_fc:
    lea rax, [r8 + rdx]
    mov dword [rax + SS_ACTIVE], 1
    mov rdx, [rsp + 8]
    cmp rdx, 63
    jbe .ss_kl
    mov rdx, 63
.ss_kl:
    mov [rax + SS_KEY_LEN], edx
    push rax
    lea rdi, [rax + SS_KEY]
    mov rsi, [rsp + 8]
    call mem_copy
    pop rax
.ss_upd:
    mov rdx, [rsp + 24]
    cmp rdx, 239
    jbe .ss_vl
    mov rdx, 239
.ss_vl:
    mov [rax + SS_VAL_LEN], edx
    push rax
    lea rdi, [rax + SS_VAL]
    mov rsi, [rsp + 24]
    call mem_copy
    pop rax
    jmp .handled
.ss_rem:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_removeItem]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .handled
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call .ss_find
    test rax, rax
    jz .handled
    mov dword [rax + SS_ACTIVE], 0
    jmp .handled
.ss_find:
    push rbx
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
    xor ebx, ebx
.ssf_l:
    cmp ebx, SS_MAX_ENTRIES
    jae .ssf_no
    lea rax, [rel g_session_storage]
    imul rcx, rbx, SS_ENTRY_SIZE
    lea rcx, [rax + rcx]
    cmp dword [rcx + SS_ACTIVE], 0
    je .ssf_n
    cmp [rcx + SS_KEY_LEN], r13d
    jne .ssf_n
    push rcx
    lea rdi, [rcx + SS_KEY]
    mov rsi, r13
    mov rdx, r12
    mov rcx, r13
    call str_eq
    pop rcx
    test eax, eax
    jnz .ssf_hit
.ssf_n:
    inc ebx
    jmp .ssf_l
.ssf_hit:
    mov rax, rcx
    pop r13
    pop r12
    pop rbx
    ret
.ssf_no:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

; --- navigator.serviceWorker.register(url) -> sw_register ---
.ns_sw:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_register]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .miss
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, rbx
    call es_sync_loc
    lea rdi, [rel g_loc_href]
    mov esi, [rel g_loc_href_len]
    mov rdx, [rsp]
    mov ecx, [rsp + 8]
    call sw_register
    ; Return resolved Promise with registration object
    mov rdi, rbx
    call vm_hobj_new
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 24 + VAL_DATA], rax
    mov rdi, rbx
    lea rsi, [rsp + 24]
    mov rdx, r13
    call vm_promise_wrap
    jmp .handled

; --- caches.open(name) / caches.delete(name) -> Promise ---
.ns_caches:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_delete]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .nc_chk_open
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov qword [rsp + VAL_DATA], 0
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_wrap
    jmp .handled
.nc_chk_open:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_open]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .miss
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_SWCACHE
    cmp qword [r12 + PF_ARGC], 1
    jb .nc_w
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_dunder_cname]
    mov ecx, 7
    lea r8, [r12 + PF_ARGS]
    call vm_hobj_set
.nc_w:
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r14
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_wrap
    jmp .handled

; --- indexedDB.open(name) -> IDBOpenDBRequest ---
.ns_idb:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_open]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .miss
    lea rax, [rel s_empty]
    mov [rsp], rax
    mov qword [rsp + 8], 0
    cmp qword [r12 + PF_ARGC], 1
    jb .nidb_o
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
.nidb_o:
    mov rdi, [rsp]
    mov esi, [rsp + 8]
    call storage_idb_open
    mov r15d, eax               ; db_id
    ; Create DB object (also acts as request with .result = self so both sync & async patterns work!)
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_IDBDB
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r15
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 24 + VAL_DATA], r14
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_result]
    mov ecx, 6
    lea r8, [rsp + 24]
    call vm_hobj_set
    ; Expose method properties so `typeof db.transaction === "function"` passes
    mov dword [rsp + 24 + VAL_TYPE], JVT_NATIVE_FN
    mov dword [rsp + 24 + VAL_EXTRA], 0
    mov qword [rsp + 24 + VAL_DATA], 0
    mov qword [rsp + 24 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_transaction]
    mov ecx, 11
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_createObjStore]
    mov ecx, 17
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_put]
    mov ecx, 3
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_getAll]
    mov ecx, 6
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

; --- Math.* extras: pow, trunc, sign, clz32, random ---
.ns_math:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_pow]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .nm_trunc
    cmp qword [r12 + PF_ARGC], 2
    jb .handled
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    mov r8, rax
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    mov r9, rax
    test r9, r9
    js .nm_pow_f
    mov rax, 1
.nmp_l:
    test r9, r9
    jz .nmp_d
    test r9, 1
    jz .nmp_sq
    imul rax, r8
.nmp_sq:
    imul r8, r8
    shr r9, 1
    jmp .nmp_l
.nmp_d:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .handled
.nm_pow_f:
    lea rdi, [r12 + PF_ARGS]
    call val_to_f64
    movsd xmm1, xmm0
    mov rax, 1
    cvtsi2sd xmm0, rax
    neg r9
.nmpf_l:
    test r9, r9
    jz .nmpf_d
    divsd xmm0, xmm1
    dec r9
    jmp .nmpf_l
.nmpf_d:
    mov dword [r13 + VAL_TYPE], JVT_FLOAT
    movsd [r13 + VAL_DATA], xmm0
    jmp .handled
.nm_trunc:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_trunc]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .nm_sign
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    lea rdi, [r12 + PF_ARGS]
    call val_to_f64
    cvttsd2si rax, xmm0
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .handled
.nm_sign:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_sign]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .nm_clz
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .nms_s
    lea rdi, [r12 + PF_ARGS]
    call val_to_f64
    xorpd xmm1, xmm1
    ucomisd xmm0, xmm1
    je .nms_s
    ja .nms_p
    mov rax, -1
    jmp .nms_s
.nms_p:
    mov eax, 1
.nms_s:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .handled
.nm_clz:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_clz32]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .nm_rand
    mov eax, 32
    cmp qword [r12 + PF_ARGC], 1
    jb .nmc_s
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    test eax, eax
    jz .nmc_32
    bsr ecx, eax
    mov eax, 31
    sub eax, ecx
    jmp .nmc_s
.nmc_32:
    mov eax, 32
.nmc_s:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .handled
.nm_rand:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_random]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .miss
    mov rax, [rel g_prng_state]
    mov rcx, rax
    shl rcx, 13
    xor rax, rcx
    mov rcx, rax
    shr rcx, 7
    xor rax, rcx
    mov rcx, rax
    shl rcx, 17
    xor rax, rcx
    mov [rel g_prng_state], rax
    mov eax, eax                ; 32-bit unsigned
    cvtsi2sd xmm0, rax
    divsd xmm0, [rel es_f64_max_u32]
    mov dword [r13 + VAL_TYPE], JVT_FLOAT
    movsd [r13 + VAL_DATA], xmm0
    jmp .handled

; --- navigator.gpu.* (WebGPU) ---
.ns_nav_gpu:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_requestAdapter]
    mov ecx, 14
    call str_eq
    test eax, eax
    jz .miss
    call webgpu_request_adapter
    mov r14d, eax
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r15d, eax
    imul rcx, rax, HOBJ_SIZE
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r14
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_requestDevice]
    mov ecx, 13
    mov r8d, NFN_WGPU_REQ_DEV
    call es_set_nfn_prop
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r15
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_wrap
    jmp .handled

; --- chrome.storage.local.{set, get} ---
.ns_chrome_local:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_set]
    mov ecx, 3
    call str_eq
    test eax, eax
    jnz .chl_set
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_get]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .miss

    ; chrome.storage.local.get(keyOrArrOrObj, cb?) -> res HOBJ
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax               ; res_id
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    mov qword [r13 + VAL_LEN], 0

    cmp qword [r12 + PF_ARGC], 1
    jb .chl_get_cb
    mov eax, [r12 + PF_ARGS + VAL_TYPE]
    cmp eax, JVT_STR
    je .chl_get_str
    cmp eax, JVT_ARR
    je .chl_get_arr
    cmp eax, JVT_HOBJ
    je .chl_get_obj
    jmp .chl_get_cb

.chl_get_str:
    mov rdi, [r12 + PF_ARGS + VAL_DATA]
    mov esi, [r12 + PF_ARGS + VAL_LEN]
    lea rdx, [rsp + 32]         ; out_vp
    lea rcx, [rsp + 40]         ; out_vl
    call ext_storage_get
    test eax, eax
    jz .chl_get_cb
    mov rdi, rbx
    mov rsi, [rsp + 32]
    mov rdx, [rsp + 40]
    call vm_arena_strdup
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov rax, [rsp + 40]
    mov [rsp + VAL_LEN], rax
    mov rdi, rbx
    mov esi, r14d
    mov rdx, [r12 + PF_ARGS + VAL_DATA]
    mov rcx, [r12 + PF_ARGS + VAL_LEN]
    mov r8, rsp
    call vm_hobj_set
    jmp .chl_get_cb

.chl_get_arr:
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .chl_get_cb
    mov [rsp + 64], eax         ; arr_id
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov eax, [r11 +  rax + HARR_LEN]
    pop r11
    mov [rsp + 68], eax         ; arr_len
    xor r15d, r15d              ; i = 0
.chl_ga_l:
    cmp r15d, [rsp + 68]
    jae .chl_get_cb
    mov rdi, rbx
    mov esi, [rsp + 64]
    mov edx, r15d
    lea rcx, [rsp + 72]         ; elem JsVal (72..95)
    call vm_harr_get
    mov rdi, rbx
    lea rsi, [rsp + 72]
    lea rdx, [rsp + 48]         ; kp
    lea rcx, [rsp + 56]         ; kl
    call val_to_str
    mov rdi, [rsp + 48]
    mov esi, [rsp + 56]
    lea rdx, [rsp + 32]         ; vp
    lea rcx, [rsp + 40]         ; vl
    call ext_storage_get
    test eax, eax
    jz .chl_ga_n
    mov rdi, rbx
    mov rsi, [rsp + 32]
    mov rdx, [rsp + 40]
    call vm_arena_strdup
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov rax, [rsp + 40]
    mov [rsp + VAL_LEN], rax
    mov rdi, rbx
    mov esi, r14d
    mov rdx, [rsp + 48]
    mov rcx, [rsp + 56]
    mov r8, rsp
    call vm_hobj_set
.chl_ga_n:
    inc r15d
    jmp .chl_ga_l

.chl_get_obj:
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .chl_get_cb
    imul rax, rax, HOBJ_SIZE
    lea rax, [rbx + VM_OBJS_OFF + rax]
    mov [rsp + 64], rax         ; src_hobj_ptr
    xor r15d, r15d
.chl_go_l:
    mov r8, [rsp + 64]
    cmp r15d, [r8 + HOBJ_PROP_COUNT]
    jae .chl_get_cb
    imul rcx, r15, PROP_SIZE
    mov r9, [r8 + HOBJ_PROPS_PTR]
    add r9, rcx
    mov [rsp + 72], r9
    mov rdi, [r9 + PROP_KEY_PTR]
    mov esi, [r9 + PROP_KEY_LEN]
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call ext_storage_get
    mov r9, [rsp + 72]
    test eax, eax
    jz .chl_go_def
    mov rdi, rbx
    mov rsi, [rsp + 32]
    mov rdx, [rsp + 40]
    call vm_arena_strdup
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov rax, [rsp + 40]
    mov [rsp + VAL_LEN], rax
    mov r8, rsp
    jmp .chl_go_st
.chl_go_def:
    lea r8, [r9 + PROP_VAL]
.chl_go_st:
    mov r9, [rsp + 72]
    mov rdi, rbx
    mov esi, r14d
    mov rdx, [r9 + PROP_KEY_PTR]
    mov rcx, [r9 + PROP_KEY_LEN]
    call vm_hobj_set
    inc r15d
    jmp .chl_go_l

.chl_get_cb:
    cmp qword [r12 + PF_ARGC], 2
    jb .handled
    mov eax, [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE]
    cmp eax, JVT_FN
    je .chl_gcb_go
    cmp eax, JVT_NATIVE_FN
    jne .handled
.chl_gcb_go:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    xor edx, edx
    mov rcx, r13
    mov r8d, 1
    lea r9, [rsp + 96]
    call js_call_val
    jmp .handled

.chl_set:
    cmp qword [r12 + PF_ARGC], 1
    jb .chl_set_cb
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .chl_set_cb
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .chl_set_cb
    imul rax, rax, HOBJ_SIZE
    lea rax, [rbx + VM_OBJS_OFF + rax]
    mov [rsp + 64], rax
    xor r15d, r15d
.chl_s_l:
    mov r8, [rsp + 64]
    cmp r15d, [r8 + HOBJ_PROP_COUNT]
    jae .chl_set_cb
    imul rcx, r15, PROP_SIZE
    mov r9, [r8 + HOBJ_PROPS_PTR]
    add r9, rcx
    mov [rsp + 72], r9
    mov rdi, rbx
    lea rsi, [r9 + PROP_VAL]
    lea rdx, [rsp + 32]         ; vp
    lea rcx, [rsp + 40]         ; vl
    call val_to_str
    mov r9, [rsp + 72]
    mov rdi, [r9 + PROP_KEY_PTR]
    mov esi, [r9 + PROP_KEY_LEN]
    mov rdx, [rsp + 32]
    mov ecx, [rsp + 40]
    call ext_storage_set
    inc r15d
    jmp .chl_s_l
.chl_set_cb:
    cmp qword [r12 + PF_ARGC], 2
    jb .chl_set_ret
    mov eax, [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE]
    cmp eax, JVT_FN
    je .chl_scb_go
    cmp eax, JVT_NATIVE_FN
    jne .chl_set_ret
.chl_scb_go:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    xor edx, edx
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 96]
    call js_call_val
.chl_set_ret:
    mov rdi, rsp
    call val_set_null
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_wrap
    jmp .handled

; --- chrome.declarativeNetRequest.getBlockedCount() ---
.ns_chrome_dnr:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_getBlockedCnt]
    mov ecx, 15
    call str_eq
    test eax, eax
    jz .miss
    call ext_get_blocked_count
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .handled

; --- customElements.{define, get, whenDefined} ---
.ns_customelems:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel sv10_define]
    mov ecx, 6
    call str_eq
    test eax, eax
    jnz .ce_define
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_get]
    mov ecx, 3
    call str_eq
    test eax, eax
    jnz .ce_get
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel sv10_whenDefined]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .miss
    ; customElements.whenDefined(name) -> Promise resolved with Ctor (or undefined)
    mov rdi, rsp
    call val_set_null
    cmp qword [r12 + PF_ARGC], 1
    jb .ce_wd_w
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call val_to_str
    mov rdi, [rsp + 32]
    mov rsi, [rsp + 40]
    call _es_ce_lookup
    test rax, rax
    jz .ce_wd_w
    mov rdi, rsp
    lea rsi, [rax + CE_CTOR_VAL]
    call val_copy
.ce_wd_w:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_wrap
    jmp .handled

.ce_get:
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call val_to_str
    mov rdi, [rsp + 32]
    mov rsi, [rsp + 40]
    call _es_ce_lookup
    test rax, rax
    jz .handled
    mov rdi, r13
    lea rsi, [rax + CE_CTOR_VAL]
    call val_copy
    jmp .handled

.ce_define:
    cmp qword [r12 + PF_ARGC], 2
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call val_to_str
    mov rdi, rbx
    mov rsi, [rsp + 32]
    mov rdx, [rsp + 40]
    lea rcx, [r12 + PF_ARGS + VAL_SIZE]
    call _es_ce_define
    jmp .handled

; --- MediaSource.isTypeSupported(mime) ---
.ns_mediasource:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel sv10_isTypeSupp]
    mov ecx, 15
    call str_eq
    test eax, eax
    jz .miss
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .ms_its_ret
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call val_to_str
    mov rdi, [rsp + 32]
    mov esi, [rsp + 40]
    call mse_is_type_supported
    test eax, eax
    setnz al
    movzx eax, al
.ms_its_ret:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled

; --- URL.createObjectURL(obj) / URL.revokeObjectURL(url) ---
.ns_url:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel sv10_createObjURL]
    mov ecx, 15
    call str_eq
    test eax, eax
    jnz .url_create_obj
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel sv10_revokeObjURL]
    mov ecx, 15
    call str_eq
    test eax, eax
    jnz .handled
    jmp .miss
.url_create_obj:
    xor r14d, r14d              ; mse_id = 0 default
    cmp qword [r12 + PF_ARGC], 1
    jb .url_fmt
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .url_fmt
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    lea rdx, [rel sv10_mse_id]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .url_fmt
    mov rdi, rsp
    call val_to_int
    mov r14d, eax
.url_fmt:
    ; Build "blob:assemblium/<mse_id>" in [rsp+48..95]
    lea rdi, [rsp + 48]
    lea rsi, [rel sv10_blob_pfx]
    mov edx, 16
    call mem_copy
    movsxd rdi, r14d
    lea rsi, [rsp + 64]
    call i64_to_dec
    add rax, 16
    mov r15, rax
    mov rdi, rbx
    lea rsi, [rsp + 48]
    mov rdx, r15
    call vm_arena_strdup
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r15
    jmp .handled

; --- trustedTypes.{createPolicy, isHTML, isScript, isScriptURL} ---
.ns_trustedtypes:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel sv10_createPolicy]
    mov ecx, 12
    call str_eq
    test eax, eax
    jnz .tt_create
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel sv10_isHTML]
    mov ecx, 6
    call str_eq
    test eax, eax
    jnz .tt_is_str
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel sv10_isScript]
    mov ecx, 8
    call str_eq
    test eax, eax
    jnz .tt_is_str
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel sv10_isScriptURL]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .miss
.tt_is_str:
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .tt_b
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_STR
    sete al
.tt_b:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled
.tt_create:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .tt_p_m
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_name]
    mov ecx, 4
    lea r8, [r12 + PF_ARGS]
    call vm_hobj_set
    cmp qword [r12 + PF_ARGC], 2
    jb .tt_p_m
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_rules]
    mov ecx, 7
    lea r8, [r12 + PF_ARGS + VAL_SIZE]
    call vm_hobj_set
.tt_p_m:
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_createHTML]
    mov ecx, 10
    mov r8d, NFN_TT_HTML
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_createScript]
    mov ecx, 12
    mov r8d, NFN_TT_SCRIPT
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_createScrURL]
    mov ecx, 15
    mov r8d, NFN_TT_URL
    call es_set_nfn_prop
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

; --- AbortSignal.abort(reason) ---
.ns_abortsig:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_abort]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .miss
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov qword [rsp + VAL_DATA], 1
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_aborted]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_set
    cmp qword [r12 + PF_ARGC], 1
    jb .as_et
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_reason]
    mov ecx, 6
    lea r8, [r12 + PF_ARGS]
    call vm_hobj_set
.as_et:
    mov rdi, rbx
    mov esi, r14d
    call _es_attach_event_target
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.handled:
    mov eax, 1
    jmp .ret
.miss:
    xor eax, eax
.ret:
    add rsp, 128
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

s_pv_key_es:        db "__v", 0
s_dunder_err_es:    db "__err", 0
s_ptgt_es:          db "__ptgt__", 0
s_class_str_es:     db "class {}", 0

; ============================================================================
; es_exec_hobj_ext(rdi=vm, rsi=pf, rdx=out_val, rcx=hobj_ptr) -> eax=1/0
; Handles MessagePort, AbortController, Headers, XMLHttpRequest, Event,
; RTCPeerConnection, RTCDataChannel, Cache, IDB, Date, Object.prototype methods
; ============================================================================
es_exec_hobj_ext:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, RESP_SIZE + 96
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx                ; HOBJ*
    mov r15d, [r14 + HOBJ_FLAGS]

    ; ES6 class.toString() -> "class {}" (so /\bclass\b/.test(class{}.toString()) === true!)
    test r15d, OBJF_CLASS
    jz .chk_msgport_he
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_toString]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .chk_msgport_he
    mov dword [r13 + VAL_TYPE], JVT_STR
    lea rax, [rel s_class_str_es]
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 8
    jmp .handled
.chk_msgport_he:
    ; MessagePort.postMessage(data)
    test r15d, OBJF_MSGPORT
    jz .chk_abort
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_postMessage]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .chk_abort
    ; Look up peer port's onmessage handler and enqueue microtask!
    mov r8d, [r14 + HOBJ_EXTRA] ; peer port obj_id
    mov rdi, rbx
    mov esi, r8d
    lea rdx, [rel s_onmessage]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .handled
    cmp dword [rsp + VAL_TYPE], JVT_FN
    jne .handled
    mov r15d, [rsp + VAL_DATA]  ; onmessage fn_idx
    ; Create { data: arg0 } event object
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov [rsp + 64], eax
    cmp qword [r12 + PF_ARGC], 1
    jb .mp_enq
    mov rdi, rbx
    mov esi, [rsp + 64]
    lea rdx, [rel s_data]
    mov ecx, 4
    lea r8, [r12 + PF_ARGS]
    call vm_hobj_set
.mp_enq:
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 64]
    mov [rsp + 24 + VAL_DATA], rax
    mov rdi, rbx
    mov esi, r15d
    mov edx, -1
    lea rcx, [rsp + 24]
    xor r8d, r8d
    call vm_enqueue_mt
    jmp .handled

.chk_abort:
    test r15d, OBJF_ABORTCTRL
    jz .chk_headers
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_abort]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .chk_headers
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov qword [rsp + VAL_DATA], 1
    mov rdi, rbx
    mov esi, [r14 + HOBJ_EXTRA] ; signal obj_id
    lea rdx, [rel s_aborted]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, [r14 + HOBJ_EXTRA]
    lea rdx, [rel s_abort]
    mov ecx, 5
    call _es_et_dispatch_type
    jmp .handled

.chk_headers:
    test r15d, OBJF_ITER
    jnz .chk_iter
    test r15d, OBJF_HEADERS
    jz .chk_event
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_keys]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .hdr_keys
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_set]
    mov ecx, 3
    call str_eq
    test eax, eax
    jnz .hdr_set
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_append]
    mov ecx, 6
    call str_eq
    test eax, eax
    jnz .hdr_set
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_get]
    mov ecx, 3
    call str_eq
    test eax, eax
    jnz .hdr_get
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_has]
    mov ecx, 3
    call str_eq
    test eax, eax
    jnz .hdr_has
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_delete]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .chk_event
    ; Headers.delete(k)
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov esi, [r14 + HOBJ_EXTRA]
    call .hdr_find
    test eax, eax
    js .handled
    mov rdi, rsp
    call val_set_null
    mov rdi, rbx
    mov esi, [r14 + HOBJ_EXTRA]
    mov edx, eax
    mov rcx, rsp
    call vm_harr_set
    jmp .handled
.hdr_keys:
    ; Headers/FormData.keys() -> iterator HOBJ with OBJF_ITER
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov ecx, [r14 + HOBJ_EXTRA]
    imul rdx, rax, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rdx + HOBJ_FLAGS], OBJF_ITER
    mov [rbx + VM_OBJS_OFF + rdx + HOBJ_EXTRA], rcx
    mov qword [rbx + VM_OBJS_OFF + rdx + HOBJ_EXTRA2], 0
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    jmp .handled
.chk_iter:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_next]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .chk_event
    ; Advance iterator: return { value, done }
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov [rsp + 32], eax         ; res HOBJ
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    mov eax, [r14 + HOBJ_EXTRA] ; keys arr_id
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov ecx, [r11 +  rax + HARR_LEN]
    pop r11
    mov edx, [r14 + HOBJ_EXTRA2] ; cur idx
.it_skip_null:
    cmp edx, ecx
    jae .it_eof
    push rcx
    push rdx
    sub rsp, 32
    mov rdi, rbx
    mov esi, [r14 + HOBJ_EXTRA]
    mov rcx, rsp
    call vm_harr_get
    mov eax, [rsp + VAL_TYPE]
    test eax, eax
    jnz .it_got
    add rsp, 32
    pop rdx
    pop rcx
    inc edx
    jmp .it_skip_null
.it_got:
    ; Set res.value = [rsp], res.done = false, advance HOBJ_EXTRA2 = edx + 1
    mov rdi, rbx
    mov esi, [rsp + 32 + 16 + 32]
    lea rdx, [rel s_value]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_set
    add rsp, 32
    pop rdx
    pop rcx
    inc edx
    mov [r14 + HOBJ_EXTRA2], rdx
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov qword [rsp + VAL_DATA], 0
    mov rdi, rbx
    mov esi, [rsp + 32]
    lea rdx, [rel s_done]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
    jmp .handled
.it_eof:
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov qword [rsp + VAL_DATA], 1
    mov rdi, rbx
    mov esi, [rsp + 32]
    lea rdx, [rel s_done]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
    jmp .handled
.hdr_set:
    cmp qword [r12 + PF_ARGC], 2
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov esi, [r14 + HOBJ_EXTRA]
    call .hdr_find
    test eax, eax
    js .hdr_push
    mov rdi, rbx
    mov esi, [r14 + HOBJ_EXTRA2]
    mov edx, eax
    lea rcx, [r12 + PF_ARGS + VAL_SIZE]
    call vm_harr_set
    jmp .handled
.hdr_push:
    mov rdi, rbx
    mov esi, [r14 + HOBJ_EXTRA]
    lea rdx, [r12 + PF_ARGS]
    call vm_harr_push
    mov rdi, rbx
    mov esi, [r14 + HOBJ_EXTRA2]
    lea rdx, [r12 + PF_ARGS + VAL_SIZE]
    call vm_harr_push
    jmp .handled
.hdr_get:
    mov rdi, r13
    call val_set_js_null
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov esi, [r14 + HOBJ_EXTRA]
    call .hdr_find
    test eax, eax
    js .handled
    mov rdi, rbx
    mov esi, [r14 + HOBJ_EXTRA2]
    mov edx, eax
    mov rcx, r13
    call vm_harr_get
    jmp .handled
.hdr_has:
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .hh_b
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov esi, [r14 + HOBJ_EXTRA]
    call .hdr_find
    test eax, eax
    setns al
    movzx eax, al
.hh_b:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled
.hdr_find:
    ; esi=keys_arr_id, [rsp+8]=key_ptr, [rsp+16]=key_len -> eax=idx or -1
    push r12
    push r13
    mov r12d, esi
    shl rsi, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r13d, [r11 +  rsi + HARR_LEN]
    pop r11
    xor ecx, ecx
.hf_l:
    cmp ecx, r13d
    jae .hf_no
    push rcx
    sub rsp, 32
    mov rdi, rbx
    mov esi, r12d
    mov edx, ecx
    mov rcx, rsp
    call vm_harr_get
    cmp dword [rsp + VAL_TYPE], JVT_STR
    jne .hf_n
    mov rdi, [rsp + VAL_DATA]
    mov rsi, [rsp + VAL_LEN]
    mov rdx, [rsp + 32 + 8 + 16 + 8]
    mov rcx, [rsp + 32 + 8 + 16 + 16]
    call str_eq_ci
    test eax, eax
    jnz .hf_hit
.hf_n:
    add rsp, 32
    pop rcx
    inc ecx
    jmp .hf_l
.hf_hit:
    add rsp, 32
    pop rax
    pop r13
    pop r12
    ret
.hf_no:
    mov eax, -1
    pop r13
    pop r12
    ret

.chk_event:
    test r15d, OBJF_EVENT
    jz .chk_xhr
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_preventDefault]
    mov ecx, 14
    call str_eq
    test eax, eax
    jz .ev_sp
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov qword [rsp + VAL_DATA], 1
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_defaultPrevented]
    mov ecx, 16
    mov r8, rsp
    call vm_hobj_set
    jmp .handled
.ev_sp:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_stopPropagation]
    mov ecx, 15
    call str_eq
    test eax, eax
    jz .ev_sip
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov qword [rsp + VAL_DATA], 1
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_dunder_stopped]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    jmp .handled
.ev_sip:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_stopImmProp]
    mov ecx, 24
    call str_eq
    test eax, eax
    jz .ev_cpath
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov qword [rsp + VAL_DATA], 1
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_dunder_stopped]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_dunder_immstop]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    jmp .handled
.ev_cpath:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_composedPath]
    mov ecx, 12
    call str_eq
    test eax, eax
    jz .chk_xhr
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    mov rdx, r13
    call es_event_composed_path
    jmp .handled

; --- XMLHttpRequest (CRITICAL for unmodified htmx.min.js!) ---
.chk_xhr:
    test r15d, OBJF_XHR
    jz .chk_swcache
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_open]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .xhr_open
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_send]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .xhr_send
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_setReqHeader]
    mov ecx, 16
    call str_eq
    test eax, eax
    jnz .handled
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_overrideMimeType]
    mov ecx, 16
    call str_eq
    test eax, eax
    jnz .handled
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_getRespHeader]
    mov ecx, 17
    call str_eq
    test eax, eax
    jnz .xhr_grh
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_getAllRespHdrs]
    mov ecx, 21
    call str_eq
    test eax, eax
    jnz .xhr_garh
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_addEventListener]
    mov ecx, 16
    call str_eq
    test eax, eax
    jnz .xhr_addel
    jmp .chk_swcache

.xhr_addel:
    cmp qword [r12 + PF_ARGC], 2
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call val_to_str
    mov rdi, [rsp + 32]
    mov rsi, [rsp + 40]
    lea rdx, [rel s_load]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .xae_rsc
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_onload]
    mov ecx, 6
    lea r8, [r12 + PF_ARGS + VAL_SIZE]
    call vm_hobj_set
    jmp .handled
.xae_rsc:
    mov rdi, [rsp + 32]
    mov rsi, [rsp + 40]
    lea rdx, [rel s_readystatechange]
    mov ecx, 16
    call str_eq
    test eax, eax
    jz .handled
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_onreadystatechg]
    mov ecx, 18
    lea r8, [r12 + PF_ARGS + VAL_SIZE]
    call vm_hobj_set
    jmp .handled

.xhr_open:
    cmp qword [r12 + PF_ARGC], 2
    jb .handled
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_dunder_method]
    mov ecx, 8
    lea r8, [r12 + PF_ARGS]
    call vm_hobj_set
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_dunder_url]
    mov ecx, 5
    lea r8, [r12 + PF_ARGS + VAL_SIZE]
    call vm_hobj_set
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov qword [rsp + VAL_DATA], 1
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_readyState]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_set
    jmp .handled

.xhr_send:
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_dunder_url]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .handled
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call val_to_str
    ; Resolve URL against g_loc_href
    mov rdi, [rsp + 32]
    mov rsi, [rsp + 40]
    lea rdx, [r12 + PF_SCRATCH]
    mov ecx, 1020
    mov r8, rbx
    call es_resolve_href
    test rax, rax
    jg .xs_have_url
    mov rdx, [rsp + 40]
    cmp rdx, 1020
    jbe .xs_cl
    mov rdx, 1020
.xs_cl:
    lea rdi, [r12 + PF_SCRATCH]
    mov rsi, [rsp + 32]
    push rdx
    call mem_copy
    pop rax
.xs_have_url:
    mov [rsp + 48], rax         ; resolved url len
    ; Determine HTTP method (GET=0, POST=1)
    mov dword [rsp + 56], HTTP_GET
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_dunder_method]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .xs_fetch
    cmp dword [rsp + VAL_TYPE], JVT_STR
    jne .xs_fetch
    mov rax, [rsp + VAL_DATA]
    cmp byte [rax], 'P'
    je .xs_post
    cmp byte [rax], 'p'
    jne .xs_fetch
.xs_post:
    mov dword [rsp + 56], HTTP_POST
.xs_fetch:
    ; Optional POST body
    xor r8, r8
    xor r9, r9
    cmp qword [r12 + PF_ARGC], 1
    jb .xs_do
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NULL
    je .xs_do
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 64]
    lea rcx, [rsp + 72]
    call val_to_str
    mov r8, [rsp + 64]
    mov r9, [rsp + 72]
.xs_do:
    lea rdi, [rsp + 96]
    mov esi, RESP_SIZE
    push r8
    push r9
    call mem_zero
    pop r8                      ; body_len -> r8
    pop rcx                     ; body_ptr -> rcx
    lea rdi, [r12 + PF_SCRATCH]
    mov rsi, [rsp + 48]
    mov edx, [rsp + 56]
    lea r9, [rsp + 96]
    call http_fetch
    ; Copy response body into VM arena
    mov r15d, [rsp + 96 + RESP_STATUS]
    mov rdi, rbx
    mov rsi, [rsp + 96 + RESP_BODY_PTR]
    mov rdx, [rsp + 96 + RESP_BODY_LEN]
    test rsi, rsi
    jz .xs_ebody
    push rdx
    call vm_arena_strdup
    pop rcx
    jmp .xs_sbody
.xs_ebody:
    lea rax, [rel s_empty]
    xor ecx, ecx
.xs_sbody:
    mov [rsp + 64], rax
    mov [rsp + 72], rcx
    lea rdi, [rsp + 96]
    call http_response_free
    ; Set xhr.status, xhr.readyState=4, xhr.responseText, xhr.response, xhr.responseURL
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov [rsp + VAL_DATA], r15
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_status]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set
    mov qword [rsp + VAL_DATA], 4
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_readyState]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov rax, [rsp + 64]
    mov [rsp + VAL_DATA], rax
    mov rax, [rsp + 72]
    mov [rsp + VAL_LEN], rax
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_responseText]
    mov ecx, 12
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_response]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_set
    ; Set xhr.responseURL = resolved URL
    mov rdi, rbx
    lea rsi, [r12 + PF_SCRATCH]
    mov rdx, [rsp + 48]
    call vm_arena_strdup
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov rax, [rsp + 48]
    mov [rsp + VAL_LEN], rax
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_responseURL]
    mov ecx, 11
    mov r8, rsp
    call vm_hobj_set
    ; Fire onload / onreadystatechange if set!
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_onload]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .xs_rsc
    cmp dword [rsp + VAL_TYPE], JVT_FN
    jne .xs_rsc
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [r12 + PF_OBJ]
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 24]
    call js_call_val
.xs_rsc:
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_onreadystatechg]
    mov ecx, 18
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .handled
    cmp dword [rsp + VAL_TYPE], JVT_FN
    jne .handled
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [r12 + PF_OBJ]
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 24]
    call js_call_val
    jmp .handled

.xhr_grh:
    mov rdi, r13
    call val_set_js_null
    jmp .handled
.xhr_garh:
    mov dword [r13 + VAL_TYPE], JVT_STR
    lea rax, [rel s_empty]
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
    jmp .handled

; --- ServiceWorker CacheStorage (OBJF_SWCACHE) ---
.chk_swcache:
    test r15d, OBJF_SWCACHE
    jz .chk_idb
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_put]
    mov ecx, 3
    call str_eq
    test eax, eax
    jnz .swc_put
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_match]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .chk_idb
    ; cache.match(url) -> Promise<Response|undefined>
    mov rdi, rsp
    call val_set_null
    cmp qword [r12 + PF_ARGC], 1
    jb .swcm_w
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call val_to_str
    mov rdi, [rsp + 32]
    mov esi, [rsp + 40]
    lea rdx, [rsp + 48]         ; out_ptr
    lea rcx, [rsp + 56]         ; out_len
    lea r8, [rsp + 64]          ; out_cap
    call sw_cache_match
    test eax, eax
    jz .swcm_w
    ; Copy cached body into arena and free mmap'd buffer
    mov rdi, rbx
    mov rsi, [rsp + 48]
    mov rdx, [rsp + 56]
    call vm_arena_strdup
    mov [rsp + 72], rax
    mov rdi, [rsp + 48]
    mov rsi, [rsp + 64]
    call mem_free_pages
    ; Wrap in Response HOBJ with ok=true, status=200
    mov rdi, rbx
    call vm_hobj_new
    mov r14d, eax
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_RESPONSE
    mov rax, [rsp + 72]
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rax
    mov rax, [rsp + 56]
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], rax
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov qword [rsp + VAL_DATA], 1
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_ok_es]
    mov ecx, 2
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov qword [rsp + VAL_DATA], 200
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_status_es]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r14
.swcm_w:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_wrap
    jmp .handled

.swc_put:
    ; cache.put(url, resp_or_str) -> Promise<undefined>
    cmp qword [r12 + PF_ARGC], 2
    jb .swcp_w
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_dunder_cname]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_get
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 32]         ; cname_ptr
    lea rcx, [rsp + 40]         ; cname_len
    call val_to_str
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 48]         ; url_ptr
    lea rcx, [rsp + 56]         ; url_len
    call val_to_str
    ; Extract body from arg1 (Response HOBJ or string)
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_HOBJ
    jne .swcp_str
    mov eax, [r12 + PF_ARGS + VAL_SIZE + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_RESPONSE
    jz .swcp_str
    mov r8, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
    mov r9, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2]
    jmp .swcp_call
.swcp_str:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp + 64]
    lea rcx, [rsp + 72]
    call val_to_str
    mov r8, [rsp + 64]
    mov r9, [rsp + 72]
.swcp_call:
    mov rdi, [rsp + 32]
    mov esi, [rsp + 40]
    mov rdx, [rsp + 48]
    mov ecx, [rsp + 56]
    call sw_cache_put
.swcp_w:
    mov rdi, rsp
    call val_set_null
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_wrap
    jmp .handled

; --- IndexedDB (OBJF_IDBDB / OBJF_IDBSTORE) -> storage_idb_* ---
.chk_idb:
    test r15d, OBJF_IDBDB | OBJF_IDBSTORE
    jz .chk_rtcpc
    ; db.createObjectStore(name) / db.transaction(name) / tx.objectStore(name)
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_createObjStore]
    mov ecx, 17
    call str_eq
    test eax, eax
    jnz .idb_mk_store
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_transaction]
    mov ecx, 11
    call str_eq
    test eax, eax
    jnz .idb_mk_store
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_objectStore]
    mov ecx, 11
    call str_eq
    test eax, eax
    jnz .idb_mk_store
    ; store.put(val, key) / store.get(key) / store.delete(key) / store.getAll()
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_put]
    mov ecx, 3
    call str_eq
    test eax, eax
    jnz .idb_put
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_get]
    mov ecx, 3
    call str_eq
    test eax, eax
    jnz .idb_get
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_delete]
    mov ecx, 6
    call str_eq
    test eax, eax
    jnz .idb_del
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_getAll]
    mov ecx, 6
    call str_eq
    test eax, eax
    jnz .idb_getall
    jmp .chk_rtcpc

.idb_mk_store:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r15d, eax
    imul rcx, r15, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_IDBSTORE
    mov rax, [r14 + HOBJ_EXTRA] ; inherit db_id
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rax
    cmp qword [r12 + PF_ARGC], 1
    jb .ims_ret
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_dunder_sname]
    mov ecx, 7
    lea r8, [r12 + PF_ARGS]
    call vm_hobj_set
.ims_ret:
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r15
    jmp .handled

.idb_put:
    ; Standard W3C IDB store.put(value, key) when arg0 is HOBJ/HARR (serialize value to JSON!),
    ; OR legacy store.put(key, valStr) when arg0 is scalar string/int.
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_dunder_sname]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_get
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 32]         ; store_ptr
    lea rcx, [rsp + 40]         ; store_len
    call val_to_str

    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    je .idb_put_obj
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_ARR
    je .idb_put_obj

    ; Scalar put(key, val)
    cmp qword [r12 + PF_ARGC], 2
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 48]         ; key_ptr
    lea rcx, [rsp + 56]         ; key_len
    call val_to_str
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp + 64]         ; val_ptr
    lea rcx, [rsp + 72]         ; val_len
    call val_to_str
    jmp .idb_put_call

.idb_put_obj:
    ; W3C IDB store.put(valueObj, [key]): JSON-stringify arg0 -> val, key from arg1 (or arg0.id)
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    mov rdx, rsp                ; serialized JSON JsVal
    call json_stringify_val
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 64]         ; val_ptr
    lea rcx, [rsp + 72]         ; val_len
    call val_to_str
    cmp qword [r12 + PF_ARGC], 2
    jae .idb_put_k_arg1
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    lea rdx, [rel s_id_key]
    mov ecx, 2
    mov r8, rsp
    call vm_hobj_get
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 48]
    lea rcx, [rsp + 56]
    call val_to_str
    jmp .idb_put_call
.idb_put_k_arg1:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp + 48]         ; key_ptr
    lea rcx, [rsp + 56]         ; key_len
    call val_to_str

.idb_put_call:
    ; storage_idb_put(edi=db_id, rsi=store, edx=slen, rcx=key, r8d=klen, r9=val, [rsp+8]=vlen)
    mov eax, [rsp + 72]
    push rax
    mov edi, [r14 + HOBJ_EXTRA]
    mov rsi, [rsp + 8 + 32]
    mov edx, [rsp + 8 + 40]
    mov rcx, [rsp + 8 + 48]
    mov r8d, [rsp + 8 + 56]
    mov r9, [rsp + 8 + 64]
    call storage_idb_put
    add rsp, 8
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    test eax, eax
    setz al
    movzx eax, al
    mov [r13 + VAL_DATA], rax
    jmp .handled

.idb_get:
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_dunder_sname]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_get
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call val_to_str
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 48]
    lea rcx, [rsp + 56]
    call val_to_str
    ; storage_idb_get(edi=db_id, rsi=store, edx=slen, rcx=key, r8d=klen, r9=out_buf, [rsp+8]=out_cap)
    push qword 1020
    mov edi, [r14 + HOBJ_EXTRA]
    mov rsi, [rsp + 8 + 32]
    mov edx, [rsp + 8 + 40]
    mov rcx, [rsp + 8 + 48]
    mov r8d, [rsp + 8 + 56]
    lea r9, [r12 + PF_SCRATCH]
    call storage_idb_get
    add rsp, 8
    test rax, rax
    js .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_SCRATCH]
    mov rdx, rax
    push rax
    call vm_arena_strdup
    pop rcx
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], rcx
    jmp .handled

.idb_del:
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_dunder_sname]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_get
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call val_to_str
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 48]
    lea rcx, [rsp + 56]
    call val_to_str
    mov edi, [r14 + HOBJ_EXTRA]
    mov rsi, [rsp + 32]
    mov edx, [rsp + 40]
    mov rcx, [rsp + 48]
    mov r8d, [rsp + 56]
    call storage_idb_delete
    jmp .handled

.idb_getall:
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_dunder_sname]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_get
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call val_to_str
    mov edi, [r14 + HOBJ_EXTRA]
    mov rsi, [rsp + 32]
    mov edx, [rsp + 40]
    lea rcx, [r12 + PF_SCRATCH]
    mov r8d, 1020
    call storage_idb_getall
    test rax, rax
    jle .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_SCRATCH]
    mov rdx, rax
    mov rcx, r13
    call json_parse_str
    jmp .handled

; --- WebRTC RTCPeerConnection / RTCDataChannel -> extern webrtc_* ---
.chk_rtcpc:
    test r15d, OBJF_RTCPC
    jz .chk_rtcdc
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_createOffer]
    mov ecx, 11
    call str_eq
    test eax, eax
    jnz .rtc_offer
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_createAnswer]
    mov ecx, 12
    call str_eq
    test eax, eax
    jnz .rtc_answer
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_setLocalDesc]
    mov ecx, 19
    call str_eq
    test eax, eax
    jnz .rtc_setloc
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_setRemoteDesc]
    mov ecx, 20
    call str_eq
    test eax, eax
    jnz .rtc_setrem
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_createDataChan]
    mov ecx, 17
    call str_eq
    test eax, eax
    jnz .rtc_dc
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_connectStep]
    mov ecx, 11
    call str_eq
    test eax, eax
    jnz .rtc_step
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_close]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .chk_rtcdc
    mov edi, [r14 + HOBJ_EXTRA]
    call webrtc_close
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel s_closed]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 6
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_connState]
    mov ecx, 15
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_iceConnState]
    mov ecx, 18
    mov r8, rsp
    call vm_hobj_set
    mov qword [r14 + HOBJ_EXTRA], -1
    jmp .handled

.rtc_offer:
    mov edi, [r14 + HOBJ_EXTRA]
    lea rsi, [r12 + PF_SCRATCH]
    mov edx, 1020
    call webrtc_create_offer
    lea r15, [rel s_offer]
    mov qword [rsp + 56], 5
    jmp .rtc_sdp_wrap
.rtc_answer:
    mov edi, [r14 + HOBJ_EXTRA]
    lea rsi, [r12 + PF_SCRATCH]
    mov edx, 1020
    call webrtc_create_answer
    lea r15, [rel s_answer]
    mov qword [rsp + 56], 6
.rtc_sdp_wrap:
    test rax, rax
    jns .rsw_ok
    xor eax, eax
.rsw_ok:
    mov rdi, rbx
    lea rsi, [r12 + PF_SCRATCH]
    mov rdx, rax
    push rax
    call vm_arena_strdup
    pop rcx
    mov [rsp + 64], rax
    mov [rsp + 72], rcx
    mov rdi, rbx
    call vm_hobj_new
    mov [rsp + 48], eax
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], r15
    mov rax, [rsp + 56]
    mov [rsp + VAL_LEN], rax
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel s_type]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
    mov rax, [rsp + 64]
    mov [rsp + VAL_DATA], rax
    mov rax, [rsp + 72]
    mov [rsp + VAL_LEN], rax
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel s_sdp]
    mov ecx, 3
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 48]
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_wrap
    jmp .handled

.rtc_setloc:
    mov r15d, 0
    jmp .rtc_setdesc
.rtc_setrem:
    mov r15d, 1
.rtc_setdesc:
    cmp qword [r12 + PF_ARGC], 1
    jb .rsd_w
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .rsd_str
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    lea rdx, [rel s_sdp]
    mov ecx, 3
    mov r8, rsp
    call vm_hobj_get
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call val_to_str
    jmp .rsd_call
.rsd_str:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call val_to_str
.rsd_call:
    test r15d, r15d
    jz .rsd_w
    mov edi, [r14 + HOBJ_EXTRA]
    mov rsi, [rsp + 32]
    mov edx, [rsp + 40]
    call webrtc_set_remote_desc
.rsd_w:
    mov rdi, rsp
    call val_set_null
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_wrap
    jmp .handled

.rtc_dc:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r15d, eax
    lea rax, [rel s_empty]
    mov [rsp + 32], rax
    mov qword [rsp + 40], 0
    cmp qword [r12 + PF_ARGC], 1
    jb .rdc_c
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call val_to_str
.rdc_c:
    mov edi, [r14 + HOBJ_EXTRA]
    mov rsi, [rsp + 32]
    mov edx, [rsp + 40]
    call webrtc_create_channel
    imul rcx, r15, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_RTCDC
    mov rax, [r14 + HOBJ_EXTRA]
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rax
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov rax, [rsp + 32]
    mov [rsp + VAL_DATA], rax
    mov rax, [rsp + 40]
    mov [rsp + VAL_LEN], rax
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_label]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel s_connecting]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 10
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_readyState]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_set
    ; Link peer.__dc = chan so es_rtc_poll_all delivers onmessage & readyState!
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r15
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_dunder_dc]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r15
    jmp .handled

.rtc_step:
    mov esi, 50
    cmp qword [r12 + PF_ARGC], 1
    jb .rs_go
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    mov esi, eax
.rs_go:
    mov edi, [r14 + HOBJ_EXTRA]
    call webrtc_connect_step
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    mov edi, [r14 + HOBJ_EXTRA]
    call webrtc_get_state
    cmp eax, 2
    jl .handled
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel s_connected]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 9
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_connState]
    mov ecx, 15
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_iceConnState]
    mov ecx, 18
    mov r8, rsp
    call vm_hobj_set
    mov qword [r14 + HOBJ_EXTRA], -1
    jmp .handled

.chk_rtcdc:
    test r15d, OBJF_RTCDC
    jz .chk_date
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_send]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .chk_rtcdc_recv
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 32]
    lea rcx, [rsp + 40]
    call val_to_str
    mov edi, [r14 + HOBJ_EXTRA]
    mov rsi, [rsp + 32]
    mov edx, [rsp + 40]
    call webrtc_send
    jmp .handled
.chk_rtcdc_recv:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_recv_es]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .chk_date
    mov ecx, 50
    cmp qword [r12 + PF_ARGC], 1
    jb .rdc_rv
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    mov ecx, eax
.rdc_rv:
    mov edi, [r14 + HOBJ_EXTRA]
    lea rsi, [r12 + PF_SCRATCH]
    mov edx, 1020
    call webrtc_recv
    test rax, rax
    jle .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_SCRATCH]
    mov rdx, rax
    push rax
    call vm_arena_strdup
    pop rcx
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], rcx
    jmp .handled

.chk_date:
    test r15d, OBJF_DATE
    jz .chk_objproto
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_getTime]
    mov ecx, 7
    call str_eq
    test eax, eax
    jnz .dt_time
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_toISOString]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .chk_objproto
    mov dword [r13 + VAL_TYPE], JVT_STR
    lea rax, [rel s_iso_stub]
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 24
    jmp .handled
.dt_time:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov rax, [r14 + HOBJ_EXTRA]
    mov [r13 + VAL_DATA], rax
    jmp .handled

; --- Object.prototype fallback methods on any HOBJ ---
.chk_objproto:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_hasOwnProperty]
    mov ecx, 14
    call str_eq
    test eax, eax
    jz .cop_ts
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .cop_b
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    call vm_hobj_has_own
.cop_b:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled
.cop_ts:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_toString]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .miss
    ; Only handle if object has no own/proto toString method
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel s_toString]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jnz .miss
    mov dword [r13 + VAL_TYPE], JVT_STR
    lea rax, [rel s_tag_obj]
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 15
    jmp .handled

.handled:
    mov eax, 1
    jmp .ret
.miss:
    xor eax, eax
.ret:
    add rsp, RESP_SIZE + 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; es_exec_fn_method(rdi=vm, rsi=pf, rdx=out_val)
; Handles Function.prototype.call, .apply, .bind, .toString
; Works on BOTH JVT_FN and JVT_NATIVE_FN!
; ============================================================================
es_exec_fn_method:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 448                ; [rsp..383]=args_tmp (16*24), [rsp+384..407]=this_tmp
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, [r12 + PF_MPTR]
    mov r15, [r12 + PF_MLEN]

    ; fn.call(thisArg, ...args)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_call]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .do_call

    ; fn.apply(thisArg, argsArr)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_apply]
    mov ecx, 5
    call str_eq
    test eax, eax
    jnz .do_apply

    ; fn.bind(thisArg, ...boundArgs)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_bind]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .do_bind

    ; fn.toString()
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_toString]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .chk_fn_hasown
    mov dword [r13 + VAL_TYPE], JVT_STR
    lea rax, [rel s_fn_src_str]
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 29
    jmp .done

.chk_fn_hasown:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_hasOwnProperty]
    mov ecx, 14
    call str_eq
    test eax, eax
    jz .chk_fn_prop_call
    mov rdi, rbx
    mov esi, NFN_OBJ_HASOWN
    lea rdx, [r12 + PF_OBJ]
    lea rcx, [r12 + PF_ARGS]
    mov r8d, [r12 + PF_ARGC]
    mov r9, r13
    call es_call_native_fn
    jmp .done

.chk_fn_prop_call:
    ; Method attached as property on function object (e.g. fn.helper())
    cmp dword [r12 + PF_OBJ + VAL_TYPE], JVT_FN
    jne .done
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    call vm_get_fn_obj
    test eax, eax
    js .done
    mov rdi, rbx
    mov esi, eax
    mov rdx, r14
    mov rcx, r15
    lea r8, [rsp + 384]
    call vm_hobj_get
    test eax, eax
    jz .done
    mov rdi, rbx
    lea rsi, [rsp + 384]
    lea rdx, [r12 + PF_OBJ]
    lea rcx, [r12 + PF_ARGS]
    mov r8d, [r12 + PF_ARGC]
    mov r9, r13
    call js_call_val
    jmp .done

.do_call:
    lea rdi, [rsp + 384]
    call val_set_null
    xor r8d, r8d
    lea rcx, [r12 + PF_ARGS + VAL_SIZE]
    cmp qword [r12 + PF_ARGC], 1
    jb .call_go
    lea rdi, [rsp + 384]
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    mov r8, [r12 + PF_ARGC]
    dec r8
.call_go:
    mov rdi, rbx
    lea rsi, [r12 + PF_OBJ]
    lea rdx, [rsp + 384]
    mov r9, r13
    call js_call_val
    jmp .done

.do_apply:
    lea rdi, [rsp + 384]
    call val_set_null
    xor r8d, r8d
    cmp qword [r12 + PF_ARGC], 1
    jb .apply_go
    lea rdi, [rsp + 384]
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    cmp qword [r12 + PF_ARGC], 2
    jb .apply_go
    mov eax, [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE]
    cmp eax, JVT_ARR
    je .apply_arr
    cmp eax, JVT_HOBJ
    jne .apply_go
    ; Array-like (e.g. arguments HOBJ!)
    mov r14d, [r12 + PF_ARGS + VAL_SIZE + VAL_DATA]
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_length]
    mov ecx, 6
    lea r8, [rsp + 416]
    call vm_hobj_get
    test eax, eax
    jz .apply_go
    lea rdi, [rsp + 416]
    call val_to_int
    cmp rax, 16
    jbe .aal_ok
    mov eax, 16
.aal_ok:
    mov r15d, eax
    xor ecx, ecx
.aal_l:
    cmp ecx, r15d
    jae .aal_d
    push rcx
    mov rdi, rcx
    lea rsi, [rsp + 8 + 416]
    call i64_to_dec
    mov rcx, [rsp]
    imul rdx, rcx, VAL_SIZE
    lea r8, [rsp + 8 + rdx]
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rsp + 8 + 416]
    mov rcx, rax
    call vm_hobj_get
    pop rcx
    inc ecx
    jmp .aal_l
.aal_d:
    mov r8d, r15d
    jmp .apply_go
.apply_arr:
    mov r14d, [r12 + PF_ARGS + VAL_SIZE + VAL_DATA]
    shl r14, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r8d, [r11 +  r14 + HARR_LEN]
    pop r11
    cmp r8d, 16
    jbe .aa_cp
    mov r8d, 16
.aa_cp:
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov rsi, [r11 +  r14 + HARR_DATA]
    pop r11
    mov rdi, rsp
    imul rdx, r8, VAL_SIZE
    push r8
    test rdx, rdx
    jz .aa_nc
    call mem_copy
.aa_nc:
    pop r8
.apply_go:
    mov rdi, rbx
    lea rsi, [r12 + PF_OBJ]
    lea rdx, [rsp + 384]
    mov rcx, rsp
    mov r9, r13
    call js_call_val
    jmp .done

.do_bind:
    ; Allocate a new JsFunc marked FN_FLAG_BOUND wrapping PF_OBJ + thisArg + boundArgs!
    mov eax, [rbx + VM_FN_COUNT]
    cmp eax, VM_MAX_FUNCS
    jae .done
    mov r14d, eax
    inc dword [rbx + VM_FN_COUNT]
    imul rcx, r14, FN_SIZE
    lea r15, [rbx + VM_FUNCS_OFF + rcx]
    mov rdi, r15
    mov esi, FN_SIZE
    call mem_zero
    mov dword [r15 + FN_ENV_ID], -1
    mov dword [r15 + FN_OBJ_ID], -1
    mov dword [r15 + FN_REST_IDX], -1
    mov dword [r15 + FN_FLAGS], FN_FLAG_BOUND
    mov eax, [r12 + PF_OBJ + VAL_DATA]
    mov [r15 + FN_BOUND_TARGET], eax
    xor ecx, ecx
    cmp dword [r12 + PF_OBJ + VAL_TYPE], JVT_NATIVE_FN
    sete cl
    mov [r15 + FN_BOUND_IS_NAT], ecx
    mov dword [r15 + FN_BOUND_ARGS], -1
    cmp qword [r12 + PF_ARGC], 1
    jb .bind_ret
    lea rdi, [r15 + FN_BOUND_THIS]
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    cmp qword [r12 + PF_ARGC], 2
    jb .bind_ret
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [r15 + FN_BOUND_ARGS], eax
    mov ecx, 1
.ba_l:
    cmp rcx, [r12 + PF_ARGC]
    jae .bind_ret
    push rcx
    imul rax, rcx, VAL_SIZE
    mov rdi, rbx
    mov esi, [r15 + FN_BOUND_ARGS]
    lea rdx, [r12 + PF_ARGS + rax]
    call vm_harr_push
    pop rcx
    inc rcx
    jmp .ba_l
.bind_ret:
    mov dword [r13 + VAL_TYPE], JVT_FN
    mov [r13 + VAL_DATA], r14
    mov qword [r13 + VAL_LEN], 0

.done:
    add rsp, 448
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; es_call_native_fn(rdi=vm, esi=nfn_id, rdx=this_val, rcx=args, r8d=argc, r9=out_val)
; Executes first-class built-in prototype methods (e.g. [].slice.call(arguments, 2),
; Object.prototype.hasOwnProperty.call(obj, key), Object.prototype.toString.call(v))!
; ============================================================================
es_call_native_fn:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, PF_FRAME + 64
    mov rbx, rdi                ; vm
    mov r14d, esi               ; nfn_id
    mov r12, rdx                ; this_val
    mov r13, r9                 ; out_val
    mov [rsp + PF_FRAME + 0], rcx ; args
    mov [rsp + PF_FRAME + 8], r8  ; argc

    mov rdi, r13
    call val_set_null

    ; Date.prototype Native Functions (NFN_DATE_TIME .. NFN_DATE_SET)
    cmp r14d, NFN_DATE_TIME
    jb .nf_chk_v10
    cmp r14d, NFN_DATE_SET
    ja .nf_chk_v10
    xor eax, eax
    test r12, r12
    jz .nf_dt_go
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .nf_dt_go
    mov esi, [r12 + VAL_DATA]
    cmp esi, VM_MAX_OBJS
    jae .nf_dt_go
    imul rcx, rsi, HOBJ_SIZE
    mov rax, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
.nf_dt_go:
    ; rax = epoch_ms
    cmp r14d, NFN_DATE_ISO
    jne .nf_dt_tz
    mov dword [r13 + VAL_TYPE], JVT_STR
    lea rax, [rel s_iso_stub]
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 24
    jmp .done
.nf_dt_tz:
    cmp r14d, NFN_DATE_TZ
    jne .nf_dt_time
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov qword [r13 + VAL_DATA], 0
    jmp .done
.nf_dt_time:
    cmp r14d, NFN_DATE_TIME
    je .nf_dt_ret_i
    cmp r14d, NFN_DATE_SET
    je .nf_dt_ret_i
    ; Break epoch_ms into days + ms_of_day (floor division)
    cqo
    mov rcx, 86400000
    idiv rcx                    ; rax = days, rdx = ms_of_day
    test rdx, rdx
    jns .nf_dt_pos
    add rdx, rcx
    dec rax
.nf_dt_pos:
    mov r8, rax                 ; days since 1970-01-01
    mov r9, rdx                 ; ms_of_day (0..86399999)
    cmp r14d, NFN_DATE_DAY
    jne .nf_dt_hms
    ; (days + 4) mod 7 -> 0=Sun..6=Sat
    lea rax, [r8 + 4]
    cqo
    mov ecx, 7
    idiv rcx
    mov rax, rdx
    test rax, rax
    jns .nf_dt_ret_i
    add rax, 7
    jmp .nf_dt_ret_i
.nf_dt_hms:
    mov rax, r9
    xor edx, edx
    mov ecx, 1000
    div rcx                     ; rax = sec_of_day, rdx = ms
    cmp r14d, NFN_DATE_MS
    jne .nf_dt_s
    mov rax, rdx
    jmp .nf_dt_ret_i
.nf_dt_s:
    xor edx, edx
    mov ecx, 60
    div rcx                     ; rax = min_of_day, rdx = sec
    cmp r14d, NFN_DATE_SECS
    jne .nf_dt_m
    mov rax, rdx
    jmp .nf_dt_ret_i
.nf_dt_m:
    xor edx, edx
    mov ecx, 60
    div rcx                     ; rax = hour, rdx = min
    cmp r14d, NFN_DATE_MINS
    jne .nf_dt_h
    mov rax, rdx
    jmp .nf_dt_ret_i
.nf_dt_h:
    cmp r14d, NFN_DATE_HOURS
    je .nf_dt_ret_i
    ; Howard Hinnant civil_from_days(r8) -> year, month (0..11), day (1..31)
    lea rax, [r8 + 719468]      ; z
    mov r9, rax
    test rax, rax
    jns .hd_era
    sub rax, 146096
.hd_era:
    cqo
    mov rcx, 146097
    idiv rcx                    ; rax = era
    mov r10, rax
    imul rcx, r10, 146097
    sub r9, rcx                 ; doe = z - era*146097 (0..146096)
    ; yoe = (doe - doe/1460 + doe/36524 - doe/146096) / 365
    mov r11, r9
    mov rax, r9
    xor edx, edx
    mov ecx, 1460
    div rcx
    sub r11, rax
    mov rax, r9
    xor edx, edx
    mov ecx, 36524
    div rcx
    add r11, rax
    cmp r9, 146096
    jne .hd_yoe
    dec r11
.hd_yoe:
    mov rax, r11
    xor edx, edx
    mov ecx, 365
    div rcx                     ; rax = yoe (0..399)
    mov r11, rax
    ; doy = doe - (365*yoe + yoe/4 - yoe/100)
    imul rcx, r11, 365
    mov rax, r11
    shr rax, 2
    add rcx, rax
    mov rax, r11
    xor edx, edx
    mov esi, 100
    div rsi
    sub rcx, rax
    sub r9, rcx                 ; doy (0..365)
    ; mp = (5*doy + 2) / 153
    lea rax, [r9 + r9*4 + 2]
    xor edx, edx
    mov ecx, 153
    div rcx                     ; rax = mp (0..11)
    mov rsi, rax
    ; d = doy - (153*mp + 2)/5 + 1
    imul rax, rsi, 153
    add rax, 2
    xor edx, edx
    mov ecx, 5
    div rcx
    sub r9, rax
    inc r9                      ; d (1..31)
    ; m = mp + (mp < 10 ? 3 : -9)  (1..12)
    cmp rsi, 10
    jb .hd_m1
    sub rsi, 9
    jmp .hd_m2
.hd_m1:
    add rsi, 3
.hd_m2:
    ; y = yoe + era*400 + (m <= 2 ? 1 : 0)
    imul rax, r10, 400
    add rax, r11
    cmp rsi, 2
    ja .hd_sel
    inc rax
.hd_sel:
    cmp r14d, NFN_DATE_YEAR
    je .nf_dt_ret_i
    cmp r14d, NFN_DATE_MONTH
    jne .hd_day
    lea rax, [rsi - 1]          ; JS month is 0..11!
    jmp .nf_dt_ret_i
.hd_day:
    mov rax, r9
.nf_dt_ret_i:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .done

.nf_chk_v10:
    ; Detached DOM Prototype Methods (NFN_DOM_FIRST .. NFN_DOM_LAST, plus NFN_DOM_CANPLAY -> es_dom_method!)
    cmp r14d, NFN_DOM_CANPLAY
    je .nfd_go
    cmp r14d, NFN_DOM_FIRST
    jb .nf_chk_tw
    cmp r14d, NFN_DOM_LAST
    ja .nf_chk_tw
.nfd_go:
    test r12, r12
    jz .done
    ; Accept JVT_NODE or OBJ_DOCUMENT (node_idx=0)
    mov eax, [r12 + VAL_TYPE]
    cmp eax, JVT_NODE
    je .nfd_node_ok
    cmp eax, JVT_OBJ
    jne .done
    cmp qword [r12 + VAL_DATA], OBJ_DOCUMENT
    jne .done
    mov dword [rsp + PF_OBJ + VAL_TYPE], JVT_NODE
    mov qword [rsp + PF_OBJ + VAL_DATA], 0
    mov qword [rsp + PF_OBJ + VAL_LEN], 0
    jmp .nfd_args
.nfd_node_ok:
    lea rdi, [rsp + PF_OBJ]
    mov rsi, r12
    call val_copy
.nfd_args:
    mov rcx, [rsp + PF_FRAME + 8]
    cmp rcx, 16
    jbe .nfd_ac
    mov ecx, 16
.nfd_ac:
    mov [rsp + PF_ARGC], rcx
    test rcx, rcx
    jz .nfd_name
    imul rdx, rcx, VAL_SIZE
    mov rdi, rsp
    mov rsi, [rsp + PF_FRAME + 0]
    call mem_copy
.nfd_name:
    cmp r14d, NFN_DOM_CANPLAY
    jne .nfd_tbl_name
    lea rcx, [rel s_canPlayType_k]
    mov [rsp + PF_MPTR], rcx
    mov qword [rsp + PF_MLEN], 11
    jmp .nfd_call
.nfd_tbl_name:
    mov eax, r14d
    sub eax, NFN_DOM_FIRST
    shl rax, 4
    lea r8, [rel s_dom_nfn_names]
    mov rcx, [r8 + rax]
    mov [rsp + PF_MPTR], rcx
    mov rcx, [r8 + rax + 8]
    mov [rsp + PF_MLEN], rcx
.nfd_call:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call es_dom_method
    jmp .done

.nf_chk_tw:
    ; Standard W3C DOM prototype getters (200..223) and setters (230..235)
    cmp r14d, NFN_DOM_GET_FIRST
    jb .nf_chk_tw_real
    cmp r14d, NFN_DOM_GET_LAST
    ja .nf_chk_dom_set
    test r12, r12
    jz .done
    mov eax, [r12 + VAL_TYPE]
    cmp eax, JVT_NODE
    je .nfg_node
    cmp eax, JVT_OBJ
    jne .done
    cmp qword [r12 + VAL_DATA], OBJ_DOCUMENT
    jne .done
    xor esi, esi                ; document root node_idx = 0
    jmp .nfg_have_node
.nfg_node:
    mov esi, [r12 + VAL_DATA]
.nfg_have_node:
    cmp r14d, 207               ; textContent
    je .nfg_tc
    cmp r14d, 218               ; childElementCount
    je .nfg_cec
    cmp r14d, 219               ; innerHTML
    je .nfg_ih
    cmp r14d, 221               ; id
    je .nfg_attr_id
    cmp r14d, 222               ; className
    je .nfg_attr_cls
    cmp r14d, 223               ; slot
    je .nfg_attr_slot
    ; Delegate directly to es_dom_get_prop(vm, node_idx, name_ptr, name_len, out_val)
    mov eax, r14d
    sub eax, NFN_DOM_GET_FIRST
    shl rax, 4
    lea r8, [rel s_dom_get_nfn_names]
    mov rdx, [r8 + rax]
    mov rcx, [r8 + rax + 8]
    mov rdi, rbx
    mov r8, r13
    call es_dom_get_prop
    jmp .done
.nfg_tc:
    mov rdi, [rbx + VM_DOC]
    lea rdx, [rel g_dom_ser_buf]
    mov ecx, 65535
    call dom_get_text_content
    mov r15, rax
    mov rdi, rbx
    lea rsi, [rel g_dom_ser_buf]
    mov rdx, r15
    call vm_arena_strdup
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r15
    jmp .done
.nfg_cec:
    mov r8, [rbx + VM_DOC]
    cmp esi, [r8 + DOC_NODE_COUNT]
    jae .nfg_cec_z
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, esi
    shl rax, 7
    mov ecx, [r9 + rax + NODE_FIRST_CHILD]
    xor edx, edx
.nfg_cec_l:
    test ecx, ecx
    js .nfg_cec_d
    cmp ecx, [r8 + DOC_NODE_COUNT]
    jae .nfg_cec_d
    movsxd rax, ecx
    shl rax, 7
    cmp dword [r9 + rax + NODE_TYPE], NODE_ELEMENT
    jne .nfg_cec_n
    inc edx
.nfg_cec_n:
    mov ecx, [r9 + rax + NODE_NEXT_SIBLING]
    jmp .nfg_cec_l
.nfg_cec_z:
    xor edx, edx
.nfg_cec_d:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rdx
    jmp .done
.nfg_ih:
    ; Serialize children outerHTML into PF_SCRATCH (for <template> use .content fragment)
    mov r8, [rbx + VM_DOC]
    cmp esi, [r8 + DOC_NODE_COUNT]
    jae .nfg_empty_s
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, esi
    shl rax, 7
    cmp dword [r9 + rax + NODE_TAG_ID], TAG_TEMPLATE
    jne .nfg_ih_ch
    mov rdi, rbx
    call es_template_get_frag
    test eax, eax
    js .nfg_empty_s
    mov esi, eax
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, esi
    shl rax, 7
.nfg_ih_ch:
    mov r14d, [r9 + rax + NODE_FIRST_CHILD]
    xor r15d, r15d              ; total len
.nfg_ih_l:
    test r14d, r14d
    js .nfg_ih_fin
    cmp r15d, 65520
    jae .nfg_ih_fin
    mov rdi, [rbx + VM_DOC]
    mov esi, r14d
    lea rdx, [rel g_dom_ser_buf]
    add rdx, r15
    mov ecx, 65535
    sub ecx, r15d
    call dom_get_outer_html
    add r15, rax
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r14d
    shl rax, 7
    mov r14d, [r9 + rax + NODE_NEXT_SIBLING]
    jmp .nfg_ih_l
.nfg_ih_fin:
    mov rdi, rbx
    lea rsi, [rel g_dom_ser_buf]
    mov rdx, r15
    call vm_arena_strdup
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r15
    jmp .done
.nfg_attr_id:
    lea rdx, [rel s_dp_id]
    mov ecx, 2
    jmp .nfg_attr_go
.nfg_attr_cls:
    lea rdx, [rel s_dp_class_attr]
    mov ecx, 5
    jmp .nfg_attr_go
.nfg_attr_slot:
    lea rdx, [rel s_dp_slot]
    mov ecx, 4
.nfg_attr_go:
    mov rdi, [rbx + VM_DOC]
    lea r8, [rsp + PF_FRAME + 16]
    lea r9, [rsp + PF_FRAME + 24]
    call dom_get_attr
    test eax, eax
    jz .nfg_empty_s
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov rax, [rsp + PF_FRAME + 16]
    mov [r13 + VAL_DATA], rax
    mov rax, [rsp + PF_FRAME + 24]
    mov [r13 + VAL_LEN], rax
    jmp .done
.nfg_empty_s:
    mov dword [r13 + VAL_TYPE], JVT_STR
    lea rax, [rel s_dp_empty]
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
    jmp .done

.nf_chk_dom_set:
    cmp r14d, NFN_DOM_SET_FIRST
    jb .nf_chk_tw_real
    cmp r14d, NFN_DOM_SET_LAST
    ja .nf_chk_tw_real
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_NODE
    jne .done
    cmp qword [rsp + PF_FRAME + 8], 1
    jb .done
    mov r15d, [r12 + VAL_DATA]  ; node_idx
    cmp r14d, 231               ; nodeValue
    je .nfs_dom_nv
    mov rdi, rbx
    mov rsi, [rsp + PF_FRAME + 0]
    lea rdx, [rsp + PF_FRAME + 16]
    lea rcx, [rsp + PF_FRAME + 24]
    call val_to_str
    cmp r14d, 230               ; textContent
    je .nfs_dom_tc
    cmp r14d, 232               ; innerHTML
    je .nfs_dom_ih
    cmp r14d, 233               ; id
    je .nfs_dom_id
    cmp r14d, 234               ; className
    je .nfs_dom_cls
    ; 235: slot
    lea rdx, [rel s_dp_slot]
    mov ecx, 4
    jmp .nfs_dom_attr
.nfs_dom_id:
    lea rdx, [rel s_dp_id]
    mov ecx, 2
    jmp .nfs_dom_attr
.nfs_dom_cls:
    lea rdx, [rel s_dp_class_attr]
    mov ecx, 5
.nfs_dom_attr:
    mov rdi, [rbx + VM_DOC]
    mov esi, r15d
    mov r8, [rsp + PF_FRAME + 16]
    mov r9, [rsp + PF_FRAME + 24]
    call dom_set_attr
    jmp .done
.nfs_dom_tc:
    ; Per DOM spec, setting textContent to null/undefined clears text ("")
    mov rax, [rsp + PF_FRAME + 0]
    cmp dword [rax + VAL_TYPE], JVT_NULL
    jne .nfs_dom_tc_go
    lea rax, [rel s_dp_empty]
    mov [rsp + PF_FRAME + 16], rax
    mov qword [rsp + PF_FRAME + 24], 0
.nfs_dom_tc_go:
    mov rdi, [rbx + VM_DOC]
    mov esi, r15d
    mov rdx, [rsp + PF_FRAME + 16]
    mov rcx, [rsp + PF_FRAME + 24]
    call dom_set_text_content
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_characterData_es]
    mov ecx, 13
    call vm_notify_mutation
    jmp .done
.nfs_dom_ih:
    mov r8, [rbx + VM_DOC]
    cmp r15d, [r8 + DOC_NODE_COUNT]
    jae .done
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r15d
    shl rax, 7
    cmp dword [r9 + rax + NODE_TAG_ID], TAG_TEMPLATE
    jne .nfs_dom_ih_go
    mov rdi, rbx
    mov esi, r15d
    call es_template_get_frag
    test eax, eax
    js .done
    ; Inert <template>.content: parse HTML WITHOUT running es_ce_on_connect!
    mov rdi, [rbx + VM_DOC]
    mov esi, eax
    mov rdx, [rsp + PF_FRAME + 16]
    mov rcx, [rsp + PF_FRAME + 24]
    call dom_set_inner_html
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_childList_es]
    mov ecx, 9
    call vm_notify_mutation
    jmp .done
.nfs_dom_ih_go:
    mov rdi, [rbx + VM_DOC]
    mov esi, r15d
    mov rdx, [rsp + PF_FRAME + 16]
    mov rcx, [rsp + PF_FRAME + 24]
    call dom_set_inner_html
    mov rdi, rbx
    mov esi, r15d
    call es_ce_on_connect
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_childList_es]
    mov ecx, 9
    call vm_notify_mutation
    jmp .done
.nfs_dom_nv:
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_nodeValue]
    mov ecx, 9
    mov r8, [rsp + PF_FRAME + 0]
    call es_dom_set_prop
    jmp .done

.nf_chk_tw_real:
    ; TreeWalker & DOMImplementation Native Functions (118..125)
    cmp r14d, NFN_TW_PARENT
    jb .nf_chk_v10_real
    cmp r14d, NFN_IMPL_HTMLDOC
    ja .nf_chk_v10_real
    cmp r14d, NFN_IMPL_HTMLDOC
    jne .nf_do_tw
    mov dword [r13 + VAL_TYPE], JVT_OBJ
    mov qword [r13 + VAL_DATA], OBJ_DOCUMENT
    mov qword [r13 + VAL_LEN], 0
    jmp .done
.nf_do_tw:
    mov rdi, rbx
    mov esi, r14d
    mov rdx, r12
    mov rcx, r13
    call es_exec_tw_nfn
    jmp .done
.nf_chk_v10_real:
    ; v0.10.0 Web Platform Native Functions (NFN_V10_FIRST .. NFN_V10_LAST)
    cmp r14d, NFN_V10_FIRST
    jb .nf_chk_wgpu
    cmp r14d, NFN_V10_LAST
    ja .nf_chk_wgpu
    mov rdi, rbx
    mov esi, r14d
    mov rdx, r12
    mov rcx, [rsp + PF_FRAME + 0]
    mov r8d, [rsp + PF_FRAME + 8]
    mov r9, r13
    call es_exec_v10_nfn
    jmp .done

.nf_chk_wgpu:
    ; v0.8.0 WebGPU Native Functions (NFN_WGPU_REQ_DEV .. NFN_WGPU_NOOP)
    cmp r14d, NFN_WGPU_REQ_DEV
    jb .nf_chk_hasown
    cmp r14d, NFN_WGPU_NOOP
    ja .nf_chk_hasown
    mov rdi, rbx
    mov esi, r14d
    mov rdx, r12
    mov rcx, [rsp + PF_FRAME + 0]
    mov r8d, [rsp + PF_FRAME + 8]
    mov r9, r13
    call es_exec_wgpu_nfn
    jmp .done

.nf_chk_hasown:
    ; NFN_OBJ_HASOWN: Object.prototype.hasOwnProperty.call(obj, key)
    cmp r14d, NFN_OBJ_HASOWN
    jne .nf_tostring
    xor eax, eax
    cmp qword [rsp + PF_FRAME + 8], 1
    jb .nf_ho_b
    test r12, r12
    jz .nf_ho_b
    mov rdi, rbx
    mov rsi, [rsp + PF_FRAME + 0]
    lea rdx, [rsp + PF_FRAME + 16]
    lea rcx, [rsp + PF_FRAME + 24]
    call val_to_str
    mov ecx, [r12 + VAL_TYPE]
    cmp ecx, JVT_HOBJ
    je .nf_ho_hobj
    cmp ecx, JVT_NODE
    je .nf_ho_node
    cmp ecx, JVT_ARR
    je .nf_ho_arr
    cmp ecx, JVT_OBJ
    je .nf_ho_bobj
    cmp ecx, JVT_NATIVE_FN
    je .nf_ho_nfn
    cmp ecx, JVT_FN
    je .nf_ho_fn
    xor eax, eax
    jmp .nf_ho_b
.nf_ho_node:
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    call vm_get_node_expando
    test eax, eax
    js .nf_ho_zero
    mov rdi, rbx
    mov esi, eax
    mov rdx, [rsp + PF_FRAME + 16]
    mov rcx, [rsp + PF_FRAME + 24]
    call vm_hobj_has_own
    jmp .nf_ho_b
.nf_ho_bobj:
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    call vm_get_builtin_expando
    test eax, eax
    js .nf_ho_zero
    mov rdi, rbx
    mov esi, eax
    mov rdx, [rsp + PF_FRAME + 16]
    mov rcx, [rsp + PF_FRAME + 24]
    call vm_hobj_has_own
    jmp .nf_ho_b
.nf_ho_arr:
    mov eax, [r12 + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .nf_ho_zero
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov esi, [r11 +  rax + HARR_EXP_OBJ]
    pop r11
    test esi, esi
    js .nf_ho_zero
    mov rdi, rbx
    mov rdx, [rsp + PF_FRAME + 16]
    mov rcx, [rsp + PF_FRAME + 24]
    call vm_hobj_has_own
    jmp .nf_ho_b
.nf_ho_nfn:
    ; Built-in functions have own "length" and "name", NOT "prototype"
    mov rdi, [rsp + PF_FRAME + 16]
    mov rsi, [rsp + PF_FRAME + 24]
    lea rdx, [rel s_length]
    mov ecx, 6
    call str_eq
    test eax, eax
    jnz .nf_ho_b
    mov rdi, [rsp + PF_FRAME + 16]
    mov rsi, [rsp + PF_FRAME + 24]
    lea rdx, [rel s_name]
    mov ecx, 4
    call str_eq
    jmp .nf_ho_b
.nf_ho_fn:
    mov rdi, [rsp + PF_FRAME + 16]
    mov rsi, [rsp + PF_FRAME + 24]
    lea rdx, [rel s_length]
    mov ecx, 6
    call str_eq
    test eax, eax
    jnz .nf_ho_b
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    call vm_get_fn_obj
    test eax, eax
    js .nf_ho_zero
    mov rdi, rbx
    mov esi, eax
    mov rdx, [rsp + PF_FRAME + 16]
    mov rcx, [rsp + PF_FRAME + 24]
    call vm_hobj_has_own
    jmp .nf_ho_b
.nf_ho_zero:
    xor eax, eax
    jmp .nf_ho_b
.nf_ho_hobj:
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    mov rdx, [rsp + PF_FRAME + 16]
    mov rcx, [rsp + PF_FRAME + 24]
    call vm_hobj_has_own
.nf_ho_b:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .done

.nf_tostring:
    cmp r14d, NFN_OBJ_TOSTRING
    jne .nf_err_tostring
    test r12, r12
    jz .nts_undef
    mov eax, [r12 + VAL_TYPE]
    cmp eax, JVT_NULL
    je .nts_null_u
    cmp eax, JVT_ARR
    je .nts_arr
    cmp eax, JVT_STR
    je .nts_str
    cmp eax, JVT_INT
    je .nts_num
    cmp eax, JVT_FLOAT
    je .nts_num
    cmp eax, JVT_BOOL
    je .nts_bool
    cmp eax, JVT_FN
    je .nts_fn
    cmp eax, JVT_NATIVE_FN
    je .nts_fn
    cmp eax, JVT_SYMBOL
    je .nts_sym
    cmp eax, JVT_BIGINT
    je .nts_bi
    cmp eax, JVT_NODE
    je .nts_node
    cmp eax, JVT_OBJ
    je .nts_builtin_obj
    cmp eax, JVT_HOBJ
    jne .nts_obj
    mov eax, [r12 + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    mov edx, [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS]
    test edx, OBJF_CLASS
    jnz .nts_fn
    test edx, OBJF_ERROR
    jnz .nts_err
    test edx, OBJF_DATE
    jnz .nts_date
    test edx, OBJF_REGEXP
    jnz .nts_regexp
    test edx, OBJF_MAP
    jnz .nts_map
    test edx, OBJF_SET
    jnz .nts_set
    jmp .nts_obj
.nts_builtin_obj:
    mov rax, [r12 + VAL_DATA]
    cmp rax, OBJ_MATH
    je .nts_math
    cmp rax, OBJ_JSON
    je .nts_json
    jmp .nts_obj
.nts_math:  lea rax, [rel s_tag_math]
            mov ecx, 13
            jmp .nts_ret
.nts_json:  lea rax, [rel s_tag_json]
            mov ecx, 13
            jmp .nts_ret
.nts_regexp: lea rax, [rel s_tag_regexp]
            mov ecx, 15
            jmp .nts_ret
.nts_map:   lea rax, [rel s_tag_map]
            mov ecx, 12
            jmp .nts_ret
.nts_set:   lea rax, [rel s_tag_set]
            mov ecx, 12
            jmp .nts_ret
.nts_null_u:
    cmp qword [r12 + VAL_DATA], 0
    je .nts_undef
    lea rax, [rel s_tag_null]
    mov ecx, 13
    jmp .nts_ret
.nts_undef:
    lea rax, [rel s_tag_undef]
    mov ecx, 18
    jmp .nts_ret
.nts_arr:   lea rax, [rel s_tag_arr]
            mov ecx, 14
            jmp .nts_ret
.nts_str:   lea rax, [rel s_tag_str]
            mov ecx, 15
            jmp .nts_ret
.nts_num:   lea rax, [rel s_tag_num]
            mov ecx, 15
            jmp .nts_ret
.nts_bool:  lea rax, [rel s_tag_bool]
            mov ecx, 16
            jmp .nts_ret
.nts_fn:    lea rax, [rel s_tag_fn]
            mov ecx, 17
            jmp .nts_ret
.nts_sym:   lea rax, [rel s_tag_sym]
            mov ecx, 15
            jmp .nts_ret
.nts_bi:    lea rax, [rel s_tag_bigint]
            mov ecx, 15
            jmp .nts_ret
.nts_node:  lea rax, [rel s_tag_node]
            mov ecx, 20
            jmp .nts_ret
.nts_err:   lea rax, [rel s_tag_err]
            mov ecx, 14
            jmp .nts_ret
.nts_date:  lea rax, [rel s_tag_date]
            mov ecx, 13
            jmp .nts_ret
.nts_obj:   lea rax, [rel s_tag_obj]
            mov ecx, 15
.nts_ret:
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], rcx
    jmp .done

.nf_err_tostring:
    cmp r14d, NFN_OBJ_VALUEOF
    jne .nf_err_tostring_chk
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .nf_vo_cp
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel s_prim_key]
    mov ecx, 8
    mov r8, r13
    call vm_hobj_get_raw
    test eax, eax
    jnz .done
.nf_vo_cp:
    mov rdi, r13
    mov rsi, r12
    call val_copy
    jmp .done
.nf_err_tostring_chk:
    cmp r14d, NFN_ERR_TOSTRING
    jne .nf_arr_slice
    test r12, r12
    jz .nets_terr
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    je .nets_ok
.nets_terr:
    mov rdi, rbx
    mov esi, OBJ_TYPEERROR_CTOR
    lea rdx, [rel s_err_not_obj]
    mov ecx, 25
    call es_throw_err
    jmp .done
.nets_ok:
    ; Step 3-4: name = (this.name === undefined) ? "Error" : ToString(this.name)
    lea rax, [rel s_Error]
    mov [rsp + PF_FRAME + 16], rax
    mov qword [rsp + PF_FRAME + 24], 5
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel s_name]
    mov ecx, 4
    lea r8, [rsp + PF_FRAME + 32]
    call vm_hobj_get
    test eax, eax
    jz .nets_msg
    cmp dword [rsp + PF_FRAME + 32 + VAL_TYPE], JVT_NULL
    jne .nets_name_s
    cmp qword [rsp + PF_FRAME + 32 + VAL_DATA], 0
    je .nets_msg
.nets_name_s:
    mov rdi, rbx
    lea rsi, [rsp + PF_FRAME + 32]
    lea rdx, [rsp + PF_FRAME + 16]
    lea rcx, [rsp + PF_FRAME + 24]
    call val_to_str
.nets_msg:
    ; Step 5-6: msg = (this.message === undefined) ? "" : ToString(this.message)
    lea rax, [rel s_empty]
    mov [rsp + PF_P1], rax
    mov qword [rsp + PF_L1], 0
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel s_message]
    mov ecx, 7
    lea r8, [rsp + PF_FRAME + 32]
    call vm_hobj_get
    test eax, eax
    jz .nets_fmt
    cmp dword [rsp + PF_FRAME + 32 + VAL_TYPE], JVT_NULL
    jne .nets_msg_s
    cmp qword [rsp + PF_FRAME + 32 + VAL_DATA], 0
    je .nets_fmt
.nets_msg_s:
    mov rdi, rbx
    lea rsi, [rsp + PF_FRAME + 32]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call val_to_str
.nets_fmt:
    mov r8, [rsp + PF_FRAME + 24] ; name_len
    mov r9, [rsp + PF_L1]         ; msg_len
    test r8, r8
    jz .nets_ret_msg
    test r9, r9
    jz .nets_ret_name
    ; name + ": " + msg in PF_SCRATCH (clamp lengths to prevent stack overflow!)
    cmp r8, 200
    jbe .nets_r8_ok
    mov r8d, 200
.nets_r8_ok:
    cmp r9, 800
    jbe .nets_c
    mov r9d, 800
.nets_c:
    lea rdi, [rsp + PF_SCRATCH]
    mov rsi, [rsp + PF_FRAME + 16]
    mov rdx, r8
    push r8
    push r9
    call mem_copy
    pop r9
    pop r8
    mov word [rsp + PF_SCRATCH + r8], ': '
    lea rdi, [rsp + PF_SCRATCH + r8 + 2]
    mov rsi, [rsp + PF_P1]
    mov rdx, r9
    push r8
    push r9
    call mem_copy
    pop r9
    pop r8
    lea rdx, [r8 + r9 + 2]
    mov rdi, rbx
    lea rsi, [rsp + PF_SCRATCH]
    push rdx
    call vm_arena_strdup
    pop rcx
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], rcx
    jmp .done
.nets_ret_msg:
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov rax, [rsp + PF_P1]
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r9
    jmp .done
.nets_ret_name:
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov rax, [rsp + PF_FRAME + 16]
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r8
    jmp .done

.nf_arr_slice:
    ; CRITICAL for Preact: [].slice.call(arguments, 2)!
    ; Handles BOTH JVT_ARR and array-like JVT_HOBJ (arguments, NodeList)!
    cmp r14d, NFN_ARR_SLICE
    jne .nf_dispatch_pf
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_ARR
    je .nf_dispatch_pf
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    ; Convert array-like HOBJ slice to a new JVT_ARR
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel s_length]
    mov ecx, 6
    lea r8, [rsp + PF_FRAME + 32]
    call vm_hobj_get
    test eax, eax
    jz .nas_empty
    lea rdi, [rsp + PF_FRAME + 32]
    call val_to_int
    mov r14, rax                ; len
    xor r15, r15                ; start = 0
    mov [rsp + PF_FRAME + 16], r14 ; end = len
    cmp qword [rsp + PF_FRAME + 8], 1
    jb .nas_go
    mov rdi, [rsp + PF_FRAME + 0]
    call val_to_int
    mov r15, rax
    test r15, r15
    jns .nas_s_ok
    add r15, r14
    jns .nas_s_ok
    xor r15, r15
.nas_s_ok:
    cmp r15, r14
    cmova r15, r14
    cmp qword [rsp + PF_FRAME + 8], 2
    jb .nas_go
    mov rdi, [rsp + PF_FRAME + 0]
    add rdi, VAL_SIZE
    call val_to_int
    test rax, rax
    jns .nas_e_ok
    add rax, r14
    jns .nas_e_ok
    xor eax, eax
.nas_e_ok:
    cmp rax, r14
    cmova rax, r14
    mov [rsp + PF_FRAME + 16], rax
.nas_go:
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + PF_FRAME + 24], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
.nas_l:
    cmp r15, [rsp + PF_FRAME + 16]
    jae .done
    mov rdi, r15
    lea rsi, [rsp + PF_SCRATCH]
    call i64_to_dec
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rsp + PF_SCRATCH]
    mov rcx, rax
    lea r8, [rsp + PF_FRAME + 32]
    call vm_hobj_get
    mov rdi, rbx
    mov esi, [rsp + PF_FRAME + 24]
    lea rdx, [rsp + PF_FRAME + 32]
    call vm_harr_push
    inc r15
    jmp .nas_l
.nas_empty:
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    jmp .done

.nf_dispatch_pf:
    ; Handle static native functions (Object.assign, Array.isArray, performance.now, Date.now, etc.)
    cmp r14d, NFN_MAP_GET
    jae .nf_chk_ext_nfn
    cmp r14d, NFN_OBJ_ASSIGN
    jb .nf_dispatch_inst
    jmp .nf_static_setup
.nf_chk_ext_nfn:
    cmp r14d, NFN_PROM_RESOLVE
    jb .nf_dispatch_inst
.nf_static_setup:
    mov rcx, [rsp + PF_FRAME + 8]
    cmp rcx, 16
    jbe .nfs_ac
    mov ecx, 16
.nfs_ac:
    mov [rsp + PF_ARGC], rcx
    test rcx, rcx
    jz .nfs_sel
    imul rdx, rcx, VAL_SIZE
    mov rdi, rsp
    mov rsi, [rsp + PF_FRAME + 0]
    call mem_copy
.nfs_sel:
    cmp r14d, NFN_ARR_ISARRAY
    je .nfs_isarr
    cmp r14d, NFN_PERF_NOW
    je .nfs_pnow
    cmp r14d, NFN_DATE_NOW
    je .nfs_dnow
    cmp r14d, NFN_OBJ_ASSIGN
    je .nfs_oass
    cmp r14d, NFN_OBJ_KEYS
    je .nfs_okeys
    cmp r14d, NFN_OBJ_IS
    je .nfs_ois
    cmp r14d, NFN_OBJ_CREATE
    je .nfs_ocreate
    cmp r14d, NFN_OBJ_DEFPROP
    je .nfs_odef
    cmp r14d, NFN_OBJ_FREEZE
    je .nfs_ofrz
    cmp r14d, NFN_OBJ_SEAL
    je .nfs_oseal
    cmp r14d, NFN_EV_COMPOSED_PATH
    je .nfs_ev_cpath
    cmp r14d, NFN_GEN_NEXT
    je .nfs_gen_next
    cmp r14d, NFN_GEN_THROW
    je .nfs_gen_throw
    cmp r14d, NFN_GEN_RETURN
    je .nfs_gen_ret
    cmp r14d, NFN_GEN_ITER
    je .nfs_gen_iter
    cmp r14d, NFN_CL_ADD
    je .nfs_cl_add
    cmp r14d, NFN_CL_REM
    je .nfs_cl_rem
    cmp r14d, NFN_CL_TOG
    je .nfs_cl_tog
    cmp r14d, NFN_CL_CONT
    je .nfs_cl_cont
    cmp r14d, NFN_OBJ_GETPROTO
    je .nfs_ogp
    cmp r14d, NFN_OBJ_SETPROTO
    je .nfs_osp
    cmp r14d, NFN_DOMPARSER_PARSE
    je .nfs_domparse
    cmp r14d, NFN_PROM_RESOLVE
    je .nfs_pres
    cmp r14d, NFN_PROM_REJECT
    je .nfs_prej
    cmp r14d, NFN_SYM_FOR
    je .nfs_sfor
    cmp r14d, NFN_SYM_KEYFOR
    je .nfs_skf
    cmp r14d, NFN_JSON_PARSE
    je .nfs_jparse
    cmp r14d, NFN_JSON_STRINGIFY
    je .nfs_jstr
    jmp .done
.nfs_pres:
    mov dword [rsp + PF_OBJ + VAL_TYPE], JVT_OBJ
    mov qword [rsp + PF_OBJ + VAL_DATA], OBJ_PROMISE_CTOR
    lea rax, [rel s_resolve]
    mov [rsp + PF_MPTR], rax
    mov qword [rsp + PF_MLEN], 7
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_exec_promise_ns
    jmp .done
.nfs_gen_next:
    xor edx, edx
    jmp .nfs_gen_go
.nfs_gen_throw:
    mov edx, 1
    jmp .nfs_gen_go
.nfs_gen_ret:
    mov edx, 2
.nfs_gen_go:
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    xor ecx, ecx
    cmp qword [rsp + PF_ARGC], 1
    jb .nfs_gen_call
    lea rcx, [rsp + PF_ARGS]
.nfs_gen_call:
    mov r8, r13
    call vm_gen_step
    jmp .done
.nfs_gen_iter:
    mov rdi, r13
    mov rsi, r12
    call val_copy
    jmp .done
.nfs_cl_add:
    lea rax, [rel s_add]
    mov ecx, 3
    jmp .nfs_cl_go
.nfs_cl_rem:
    lea rax, [rel s_remove]
    mov ecx, 6
    jmp .nfs_cl_go
.nfs_cl_tog:
    lea rax, [rel s_toggle]
    mov ecx, 6
    jmp .nfs_cl_go
.nfs_cl_cont:
    lea rax, [rel s_contains]
    mov ecx, 8
.nfs_cl_go:
    mov [rsp + PF_MPTR], rax
    mov [rsp + PF_MLEN], rcx
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_exec_classlist
    jmp .done
.nfs_prej:
    mov dword [rsp + PF_OBJ + VAL_TYPE], JVT_OBJ
    mov qword [rsp + PF_OBJ + VAL_DATA], OBJ_PROMISE_CTOR
    lea rax, [rel s_reject]
    mov [rsp + PF_MPTR], rax
    mov qword [rsp + PF_MLEN], 6
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_exec_promise_ns
    jmp .done
.nfs_sfor:
    mov dword [rsp + PF_OBJ + VAL_TYPE], JVT_OBJ
    mov qword [rsp + PF_OBJ + VAL_DATA], OBJ_SYMBOL_CTOR
    lea rax, [rel s_for]
    mov [rsp + PF_MPTR], rax
    mov qword [rsp + PF_MLEN], 3
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call es_exec_ns_method
    jmp .done
.nfs_skf:
    mov dword [rsp + PF_OBJ + VAL_TYPE], JVT_OBJ
    mov qword [rsp + PF_OBJ + VAL_DATA], OBJ_SYMBOL_CTOR
    lea rax, [rel s_keyFor]
    mov [rsp + PF_MPTR], rax
    mov qword [rsp + PF_MLEN], 6
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call es_exec_ns_method
    jmp .done
.nfs_jparse:
    cmp qword [rsp + PF_ARGC], 1
    jb .done
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    lea rdx, [rsp + PF_P1]
    lea rcx, [rsp + PF_L1]
    call val_to_str
    mov rdi, rbx
    mov rsi, [rsp + PF_P1]
    mov rdx, [rsp + PF_L1]
    mov rcx, r13
    call json_parse_str
    jmp .done
.nfs_jstr:
    cmp qword [rsp + PF_ARGC], 1
    jb .done
    mov qword [rsp + PF_FRAME + 16], 0
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    lea rdx, [rsp + PF_SCRATCH]
    lea rcx, [rsp + PF_FRAME + 16]
    mov r8d, 1020
    xor r9d, r9d
    call json_stringify_val
    mov rdi, rbx
    lea rsi, [rsp + PF_SCRATCH]
    mov rdx, [rsp + PF_FRAME + 16]
    push rdx
    call vm_arena_strdup
    pop rcx
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], rcx
    jmp .done
.nfs_domparse:
    ; DOMParser.prototype.parseFromString(html, mime) -> detached fragment node with parsed HTML!
    mov rdi, [rbx + VM_DOC]
    mov esi, NODE_FRAGMENT
    mov edx, TAG_UNKNOWN
    call dom_create_node
    test eax, eax
    js .done
    mov r14d, eax               ; frag_node_idx
    mov dword [r13 + VAL_TYPE], JVT_NODE
    mov [r13 + VAL_DATA], rax
    cmp qword [rsp + PF_ARGC], 1
    jb .done
    mov rdi, rbx
    lea rsi, [rsp + PF_ARGS]
    lea rdx, [rsp + PF_FRAME + 16] ; html_ptr
    lea rcx, [rsp + PF_FRAME + 24] ; html_len
    call val_to_str
    mov r8, [rsp + PF_FRAME + 16]
    mov r9, [rsp + PF_FRAME + 24]
    ; If HTML contains `<template`, extract inner HTML between `<template...>` and `</template>` (htmx P()!)
    push r8
    push r9
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rel s_tmpl_open]
    mov ecx, 9
    call str_find_substr
    pop r9
    pop r8
    test rax, rax
    js .ndp_parse
    ; Advance past '>' of <template ...>
    mov rcx, rax
    add rcx, 9
.ndp_gt:
    cmp rcx, r9
    jae .ndp_parse
    cmp byte [r8 + rcx], '>'
    je .ndp_after_gt
    inc rcx
    jmp .ndp_gt
.ndp_after_gt:
    inc rcx
    lea r8, [r8 + rcx]
    sub r9, rcx
    ; Find closing `</template>`
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rel s_tmpl_close]
    mov ecx, 11
    push r8
    push r9
    call str_find_substr
    pop r9
    pop r8
    test rax, rax
    js .ndp_parse
    mov r9, rax
.ndp_parse:
    mov rdi, [rbx + VM_DOC]
    mov esi, r14d
    mov rdx, r8
    mov rcx, r9
    call dom_set_inner_html
    jmp .done
.nfs_isarr:
    xor eax, eax
    cmp qword [rsp + PF_ARGC], 1
    jb .nfs_isarr_s
    cmp dword [rsp + PF_ARGS + VAL_TYPE], JVT_ARR
    sete al
.nfs_isarr_s:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .done
.nfs_pnow:
    mov dword [rsp + PF_OBJ + VAL_TYPE], JVT_OBJ
    mov qword [rsp + PF_OBJ + VAL_DATA], OBJ_PERF_NS
    lea rax, [rel s_now]
    mov [rsp + PF_MPTR], rax
    mov qword [rsp + PF_MLEN], 3
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call es_exec_ns_method
    jmp .done
.nfs_dnow:
    mov dword [rsp + PF_OBJ + VAL_TYPE], JVT_OBJ
    mov qword [rsp + PF_OBJ + VAL_DATA], OBJ_DATE_CTOR
    lea rax, [rel s_now]
    mov [rsp + PF_MPTR], rax
    mov qword [rsp + PF_MLEN], 3
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call es_exec_ns_method
    jmp .done
.nfs_oass:
    ; Object.assign(dst, ...srcs)
    cmp qword [rsp + PF_ARGC], 1
    jb .done
    mov rdi, r13
    lea rsi, [rsp + PF_ARGS]
    call val_copy
    cmp dword [rsp + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .done
    mov r14d, [rsp + PF_ARGS + VAL_DATA]
    mov r15d, 1
.nfs_oa_l:
    cmp r15, [rsp + PF_ARGC]
    jae .done
    imul rax, r15, VAL_SIZE
    cmp dword [rsp + PF_ARGS + rax + VAL_TYPE], JVT_HOBJ
    jne .nfs_oa_n
    mov eax, [rsp + PF_ARGS + rax + VAL_DATA]
    imul rcx, rax, HOBJ_SIZE
    lea r8, [rbx + VM_OBJS_OFF + rcx]
    xor ecx, ecx
.nfs_oa_p:
    cmp ecx, [r8 + HOBJ_PROP_COUNT]
    jae .nfs_oa_n
    imul rdx, rcx, PROP_SIZE
    push rcx
    push r8
    mov r10, [r8 + HOBJ_PROPS_PTR]
    mov r9, rdx
    mov rdi, rbx
    mov esi, r14d
    mov rdx, [r10 + r9 + PROP_KEY_PTR]
    mov rcx, [r10 + r9 + PROP_KEY_LEN]
    lea r8, [r10 + r9 + PROP_VAL]
    call vm_hobj_set
    pop r8
    pop rcx
    inc ecx
    jmp .nfs_oa_p
.nfs_oa_n:
    inc r15d
    jmp .nfs_oa_l
.nfs_okeys:
    mov dword [rsp + PF_OBJ + VAL_TYPE], JVT_OBJ
    mov qword [rsp + PF_OBJ + VAL_DATA], OBJ_OBJECT_NS
    lea rax, [rel s_getOwnPropNames]
    mov [rsp + PF_MPTR], rax
    mov qword [rsp + PF_MLEN], 19
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call es_exec_ns_method
    jmp .done
.nfs_ois:
    mov dword [rsp + PF_OBJ + VAL_TYPE], JVT_OBJ
    mov qword [rsp + PF_OBJ + VAL_DATA], OBJ_OBJECT_NS
    lea rax, [rel s_is]
    mov [rsp + PF_MPTR], rax
    mov qword [rsp + PF_MLEN], 2
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call es_exec_ns_method
    jmp .done
.nfs_ocreate:
    mov rdi, rbx
    call vm_hobj_new
    mov r14d, eax
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    cmp qword [rsp + PF_ARGC], 1
    jb .done
    cmp dword [rsp + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .done
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    lea r8, [rsp + PF_ARGS]
    call vm_hobj_set
    jmp .done
.nfs_odef:
    mov dword [rsp + PF_OBJ + VAL_TYPE], JVT_OBJ
    mov qword [rsp + PF_OBJ + VAL_DATA], OBJ_OBJECT_NS
    lea rax, [rel s_defineProperty]
    mov [rsp + PF_MPTR], rax
    mov qword [rsp + PF_MLEN], 14
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call es_exec_ns_method
    jmp .done
.nfs_ofrz:
    mov dword [rsp + PF_OBJ + VAL_TYPE], JVT_OBJ
    mov qword [rsp + PF_OBJ + VAL_DATA], OBJ_OBJECT_NS
    lea rax, [rel s_freeze]
    mov [rsp + PF_MPTR], rax
    mov qword [rsp + PF_MLEN], 6
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call es_exec_ns_method
    jmp .done
.nfs_oseal:
    mov dword [rsp + PF_OBJ + VAL_TYPE], JVT_OBJ
    mov qword [rsp + PF_OBJ + VAL_DATA], OBJ_OBJECT_NS
    lea rax, [rel s_seal]
    mov [rsp + PF_MPTR], rax
    mov qword [rsp + PF_MLEN], 4
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call es_exec_ns_method
    jmp .done
.nfs_ev_cpath:
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    mov rdx, r13
    call es_event_composed_path
    jmp .done
.nfs_ogp:
    mov dword [rsp + PF_OBJ + VAL_TYPE], JVT_OBJ
    mov qword [rsp + PF_OBJ + VAL_DATA], OBJ_OBJECT_NS
    lea rax, [rel s_getPrototypeOf]
    mov [rsp + PF_MPTR], rax
    mov qword [rsp + PF_MLEN], 14
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call es_exec_ns_method
    jmp .done
.nfs_osp:
    mov dword [rsp + PF_OBJ + VAL_TYPE], JVT_OBJ
    mov qword [rsp + PF_OBJ + VAL_DATA], OBJ_OBJECT_NS
    lea rax, [rel s_setPrototypeOf]
    mov [rsp + PF_MPTR], rax
    mov qword [rsp + PF_MLEN], 14
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call es_exec_ns_method
    jmp .done

.nf_dispatch_inst:
    ; Populate synthetic PF_FRAME on stack and dispatch to vm_exec_arr / vm_exec_str!
    test r12, r12
    jz .done
    lea rdi, [rsp + PF_OBJ]
    mov rsi, r12
    call val_copy
    mov rcx, [rsp + PF_FRAME + 8]
    cmp rcx, 16
    jbe .nfp_ac
    mov ecx, 16
.nfp_ac:
    mov [rsp + PF_ARGC], rcx
    test rcx, rcx
    jz .nfp_sel
    imul rdx, rcx, VAL_SIZE
    mov rdi, rsp
    mov rsi, [rsp + PF_FRAME + 0]
    call mem_copy
.nfp_sel:
    cmp r14d, NFN_ARR_SLICE
    je .nfp_aslice
    cmp r14d, NFN_PROM_THEN
    je .nfp_pthen
    cmp r14d, NFN_PROM_CATCH
    je .nfp_pcatch
    cmp r14d, NFN_PROM_FINALLY
    je .nfp_pfinally
    cmp r14d, NFN_ARR_PUSH
    je .nfp_apush
    cmp r14d, NFN_ARR_POP
    je .nfp_apop
    cmp r14d, NFN_ARR_SHIFT
    je .nfp_ashift
    cmp r14d, NFN_ARR_UNSHIFT
    je .nfp_aunshift
    cmp r14d, NFN_ARR_SPLICE
    je .nfp_asplice
    cmp r14d, NFN_ARR_CONCAT
    je .nfp_aconcat
    cmp r14d, NFN_ARR_JOIN
    je .nfp_ajoin
    cmp r14d, NFN_ARR_INDEXOF
    je .nfp_aindexof
    cmp r14d, NFN_ARR_MAP
    je .nfp_amap
    cmp r14d, NFN_ARR_FILTER
    je .nfp_afilter
    cmp r14d, NFN_ARR_FOREACH
    je .nfp_aforeach
    cmp r14d, NFN_ARR_REDUCE
    je .nfp_areduce
    cmp r14d, NFN_ARR_SOME
    je .nfp_asome
    cmp r14d, NFN_ARR_EVERY
    je .nfp_aevery
    cmp r14d, NFN_ARR_FIND
    je .nfp_afind
    cmp r14d, NFN_STR_SLICE
    je .nfp_sslice
    cmp r14d, NFN_STR_SPLIT
    je .nfp_ssplit
    cmp r14d, NFN_STR_REPLACE
    je .nfp_srepl
    cmp r14d, NFN_STR_INDEXOF
    je .nfp_sio
    cmp r14d, NFN_STR_TRIM
    je .nfp_strim
    cmp r14d, NFN_MAP_GET
    je .nfp_mget
    cmp r14d, NFN_MAP_SET
    je .nfp_mset
    cmp r14d, NFN_MAP_HAS
    je .nfp_mhas
    cmp r14d, NFN_MAP_DELETE
    je .nfp_mdel
    cmp r14d, NFN_MAP_CLEAR
    je .nfp_mclr
    cmp r14d, NFN_SET_ADD
    je .nfp_sadd
    cmp r14d, NFN_SET_HAS
    je .nfp_shas
    cmp r14d, NFN_SET_DELETE
    je .nfp_sdel
    cmp r14d, NFN_SET_CLEAR
    je .nfp_sclr
    cmp r14d, NFN_REGEXP_EXEC
    je .nfp_rexec
    cmp r14d, NFN_REGEXP_TEST
    je .nfp_rtest
    jmp .done

%macro DISPATCH_ARR 2
    lea rax, [rel %1]
    mov [rsp + PF_MPTR], rax
    mov qword [rsp + PF_MLEN], %2
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_exec_arr
    jmp .done
%endmacro
%macro DISPATCH_STR 2
    lea rax, [rel %1]
    mov [rsp + PF_MPTR], rax
    mov qword [rsp + PF_MLEN], %2
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_exec_str
    jmp .done
%endmacro

.nfp_aslice:   DISPATCH_ARR s_slice, 5
.nfp_apush:    DISPATCH_ARR s_push, 4
.nfp_apop:     DISPATCH_ARR s_pop, 3
.nfp_ashift:   DISPATCH_ARR s_shift, 5
.nfp_aunshift: DISPATCH_ARR s_unshift, 7
.nfp_asplice:  DISPATCH_ARR s_splice, 6
.nfp_aconcat:  DISPATCH_ARR s_concat, 6
.nfp_ajoin:    DISPATCH_ARR s_join, 4
.nfp_aindexof: DISPATCH_ARR s_indexOf, 7
.nfp_amap:     DISPATCH_ARR s_map, 3
.nfp_afilter:  DISPATCH_ARR s_filter, 6
.nfp_aforeach: DISPATCH_ARR s_forEach, 7
.nfp_areduce:  DISPATCH_ARR s_reduce, 6
.nfp_asome:    DISPATCH_ARR s_some, 4
.nfp_aevery:   DISPATCH_ARR s_every, 5
.nfp_afind:    DISPATCH_ARR s_find, 4
.nfp_sslice:   DISPATCH_STR s_slice, 5
.nfp_ssplit:   DISPATCH_STR s_split, 5
.nfp_srepl:    DISPATCH_STR s_replace, 7
.nfp_sio:      DISPATCH_STR s_indexOf, 7
.nfp_strim:    DISPATCH_STR s_trim, 4
.nfp_pthen:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    xor ecx, ecx
    call vm_promise_then_catch
    jmp .done
.nfp_pcatch:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    mov ecx, 1
    call vm_promise_then_catch
    jmp .done
.nfp_pfinally:
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    mov ecx, 2
    call vm_promise_then_catch
    jmp .done

.nfp_mget:  lea rax, [rel s_get]
            mov ecx, 3
            jmp .nfp_map_go
.nfp_mset:  lea rax, [rel s_set]
            mov ecx, 3
            jmp .nfp_map_go
.nfp_mhas:  lea rax, [rel s_has]
            mov ecx, 3
            jmp .nfp_map_go
.nfp_mdel:  lea rax, [rel s_delete]
            mov ecx, 6
            jmp .nfp_map_go
.nfp_mclr:  lea rax, [rel s_clear]
            mov ecx, 5
.nfp_map_go:
    mov [rsp + PF_MPTR], rax
    mov [rsp + PF_MLEN], rcx
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .nfp_not_map
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .nfp_not_map
    imul rcx, rax, HOBJ_SIZE
    lea rcx, [rbx + VM_OBJS_OFF + rcx]
    mov edx, [rcx + HOBJ_FLAGS]
    and edx, OBJF_MAP | OBJF_WEAKMAP
    cmp edx, OBJF_MAP
    jne .nfp_not_map
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_exec_map_method
    jmp .done
.nfp_not_map:
    mov rdi, rbx
    mov esi, OBJ_TYPEERROR_CTOR
    lea rdx, [rel s_err_not_map]
    mov ecx, 52
    call es_throw_err
    jmp .done

.nfp_sadd:  lea rax, [rel s_add]
            mov ecx, 3
            jmp .nfp_set_go
.nfp_shas:  lea rax, [rel s_has]
            mov ecx, 3
            jmp .nfp_set_go
.nfp_sdel:  lea rax, [rel s_delete]
            mov ecx, 6
            jmp .nfp_set_go
.nfp_sclr:  lea rax, [rel s_clear]
            mov ecx, 5
.nfp_set_go:
    mov [rsp + PF_MPTR], rax
    mov [rsp + PF_MLEN], rcx
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .nfp_not_set
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .nfp_not_set
    imul rcx, rax, HOBJ_SIZE
    lea rcx, [rbx + VM_OBJS_OFF + rcx]
    mov edx, [rcx + HOBJ_FLAGS]
    and edx, OBJF_SET | OBJF_WEAKSET
    cmp edx, OBJF_SET
    jne .nfp_not_set
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_exec_set_method
    jmp .done
.nfp_not_set:
    mov rdi, rbx
    mov esi, OBJ_TYPEERROR_CTOR
    lea rdx, [rel s_err_not_set]
    mov ecx, 52
    call es_throw_err
    jmp .done

.nfp_rexec: lea rax, [rel s_exec]
            mov ecx, 4
            jmp .nfp_re_go
.nfp_rtest: lea rax, [rel s_test]
            mov ecx, 4
.nfp_re_go:
    mov [rsp + PF_MPTR], rax
    mov [rsp + PF_MLEN], rcx
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rcx, rax, HOBJ_SIZE
    lea rcx, [rbx + VM_OBJS_OFF + rcx]
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_exec_regexp_method
    jmp .done

.done:
    add rsp, PF_FRAME + 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; es_nfn_length(edi=nfn_id) -> eax = ES spec .length
; ============================================================================
es_nfn_length:
    xor eax, eax
    cmp edi, 61
    ja .ret
    lea rcx, [rel es_nfn_len_tbl]
    movzx eax, byte [rcx + rdi]
.ret:
    ret

; ============================================================================
; v0.8.0 WebGPU JS Host Bindings Helpers
; ============================================================================

; es_set_nfn_prop(rdi=vm, esi=hobj_id, rdx=key_ptr, rcx=key_len, r8d=nfn_id)
es_set_nfn_prop:
    sub rsp, 40
    mov dword [rsp + VAL_TYPE], JVT_NATIVE_FN
    mov dword [rsp + VAL_EXTRA], 0
    mov [rsp + VAL_DATA], r8
    mov qword [rsp + VAL_LEN], 0
    mov r8, rsp
    call vm_hobj_set
    add rsp, 40
    ret

; es_webgpu_make_ctx(rdi=vm, esi=canvas_id, rdx=out_val)
es_webgpu_make_ctx:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov [rel g_wgpu_canvas_id], r12d
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .fail
    mov r14d, eax
    imul rcx, rax, HOBJ_SIZE
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r12
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_configure]
    mov ecx, 9
    mov r8d, NFN_WGPU_CTX_CFG
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_getCurrentTex]
    mov ecx, 17
    mov r8d, NFN_WGPU_CTX_TEX
    call es_set_nfn_prop
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    mov qword [r13 + VAL_LEN], 0
.fail:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; es_wgpu_exec_cmd(rdi=vm, esi=cmd_hobj_id)
es_wgpu_exec_cmd:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    cmp esi, VM_MAX_OBJS
    jae .ret
    imul rcx, rsi, HOBJ_SIZE
    mov rax, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
    cmp rax, 16
    jae .ret
    shl rax, 5
    lea r12, [rel g_wgpu_cmds]
    add r12, rax
    cmp dword [r12 + WGCMD_DRAWN], 0
    je .ret
    mov edi, [r12 + WGCMD_PIPE]
    test edi, edi
    js .ret
    mov eax, [r12 + WGCMD_KIND]
    cmp eax, 1
    je .do_render
    cmp eax, 2
    jne .ret
    mov esi, [r12 + WGCMD_WX]
    mov edx, [r12 + WGCMD_WY]
    mov ecx, [r12 + WGCMD_WZ]
    mov r8d, [rel g_wgpu_ubuf_id]
    mov r9d, [rel g_wgpu_sbuf_id]
    call webgpu_dispatch
    jmp .ret
.do_render:
    mov esi, [r12 + WGCMD_CANVAS]
    test esi, esi
    jns .cid_ok
    mov esi, [rel g_wgpu_canvas_id]
.cid_ok:
    mov edx, [rel g_wgpu_ubuf_id]
    call webgpu_present_canvas
    mov rax, [rbx + VM_DOC]
    test rax, rax
    jz .ret
    mov dword [rax + DOC_DIRTY], 1
.ret:
    add rsp, 8
    pop r12
    pop rbx
    ret

; es_exec_wgpu_nfn(rdi=vm, esi=nfn_id, rdx=this_val, rcx=args, r8d=argc, r9=out_val)
es_exec_wgpu_nfn:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 136
    mov rbx, rdi                ; vm
    mov r14d, esi               ; nfn_id
    mov r12, rdx                ; this_val
    mov r13, r9                 ; out_val
    mov [rsp + 72], rcx         ; args
    mov [rsp + 80], r8          ; argc

    cmp r14d, NFN_WGPU_REQ_DEV
    je .wg_req_dev
    cmp r14d, NFN_WGPU_SHADER
    je .wg_shader
    cmp r14d, NFN_WGPU_RPIPE
    je .wg_rpipe
    cmp r14d, NFN_WGPU_CPIPE
    je .wg_cpipe
    cmp r14d, NFN_WGPU_BUF
    je .wg_buf
    cmp r14d, NFN_WGPU_ENC
    je .wg_enc
    cmp r14d, NFN_WGPU_WRITE_BUF
    je .wg_write_buf
    cmp r14d, NFN_WGPU_SUBMIT
    je .wg_submit
    cmp r14d, NFN_WGPU_CTX_CFG
    je .wg_ctx_cfg
    cmp r14d, NFN_WGPU_CTX_TEX
    je .wg_ctx_tex
    cmp r14d, NFN_WGPU_TEX_VIEW
    je .wg_tex_view
    cmp r14d, NFN_WGPU_BEGIN_RP
    je .wg_begin_rp
    cmp r14d, NFN_WGPU_BEGIN_CP
    je .wg_begin_cp
    cmp r14d, NFN_WGPU_FINISH
    je .wg_finish
    cmp r14d, NFN_WGPU_PASS_PIPE
    je .wg_pass_pipe
    cmp r14d, NFN_WGPU_RP_DRAW
    je .wg_rp_draw
    cmp r14d, NFN_WGPU_CP_DISP
    je .wg_cp_disp
    jmp .done                   ; NFN_WGPU_NOOP

.wg_req_dev:
    mov edi, 1
    test r12, r12
    jz .wrd_call
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .wrd_call
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .wrd_call
    imul rcx, rax, HOBJ_SIZE
    mov edi, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
.wrd_call:
    call webgpu_request_device
    ; Create queue HOBJ
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r15d, eax               ; queue_id
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_writeBuffer]
    mov ecx, 11
    mov r8d, NFN_WGPU_WRITE_BUF
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_submit]
    mov ecx, 6
    mov r8d, NFN_WGPU_SUBMIT
    call es_set_nfn_prop

    ; Create device HOBJ
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax               ; dev_id
    ; dev.queue = queue_id
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r15
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_queue]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_set
    ; dev.avx2 = webgpu_has_avx2()
    call webgpu_has_avx2
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_avx2]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
    ; Attach device methods
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_createShaderMod]
    mov ecx, 18
    mov r8d, NFN_WGPU_SHADER
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_createRenderPipe]
    mov ecx, 20
    mov r8d, NFN_WGPU_RPIPE
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_createCompPipe]
    mov ecx, 21
    mov r8d, NFN_WGPU_CPIPE
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_createBuffer]
    mov ecx, 12
    mov r8d, NFN_WGPU_BUF
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_createCmdEnc]
    mov ecx, 20
    mov r8d, NFN_WGPU_ENC
    call es_set_nfn_prop
    ; Wrap device HOBJ in resolved Promise
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r14
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_wrap
    jmp .done

.wg_shader:
    cmp qword [rsp + 80], 1
    jb .done
    mov r15, [rsp + 72]
    cmp dword [r15 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov r14d, [r15 + VAL_DATA]  ; desc_id
    ; code
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_code_k]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .done
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 88]         ; code_ptr
    lea rcx, [rsp + 96]         ; code_len
    call val_to_str
    ; optional label
    lea rax, [rel s_wgsl_def]
    mov [rsp + 104], rax
    mov qword [rsp + 112], 4
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_label]
    mov ecx, 5
    lea r8, [rsp + 24]
    call vm_hobj_get
    test eax, eax
    jz .wsh_call
    mov rdi, rbx
    lea rsi, [rsp + 24]
    lea rdx, [rsp + 104]
    lea rcx, [rsp + 112]
    call val_to_str
.wsh_call:
    mov rdi, [rsp + 88]
    mov esi, [rsp + 96]
    mov rdx, [rsp + 104]
    mov ecx, [rsp + 112]
    call webgpu_create_shader
    mov r15d, eax               ; shader_id
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    imul rcx, rax, HOBJ_SIZE
    movsxd rdx, r15d
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rdx
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
    jmp .done

.wg_rpipe:
    mov dword [rsp + 120], 1    ; kind = 1 (render/fragment)
    lea rdx, [rel s_fragment_k]
    mov ecx, 8
    jmp .wg_mk_pipe
.wg_cpipe:
    mov dword [rsp + 120], 0    ; kind = 0 (compute)
    lea rdx, [rel s_compute_k]
    mov ecx, 7
.wg_mk_pipe:
    cmp qword [rsp + 80], 1
    jb .done
    mov r15, [rsp + 72]
    cmp dword [r15 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov rdi, rbx
    mov esi, [r15 + VAL_DATA]
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .done
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    jne .done
    mov rdi, rbx
    mov esi, [rsp + VAL_DATA]
    lea rdx, [rel s_module_k]
    mov ecx, 6
    lea r8, [rsp + 24]
    call vm_hobj_get
    test eax, eax
    jz .done
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov eax, [rsp + 24 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rcx, rax, HOBJ_SIZE
    mov edi, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
    mov esi, [rsp + 120]
    call webgpu_create_pipeline
    mov r15d, eax               ; pipe_id
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    imul rcx, rax, HOBJ_SIZE
    movsxd rdx, r15d
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rdx
    mov edx, [rsp + 120]
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], rdx
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
    jmp .done

.wg_buf:
    cmp qword [rsp + 80], 1
    jb .done
    mov r15, [rsp + 72]
    cmp dword [r15 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov r14d, [r15 + VAL_DATA]
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_size_k]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .done
    mov rdi, rsp
    call val_to_int
    mov [rsp + 88], rax         ; byte_size
    mov qword [rsp + 96], 0     ; usage
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_usage_k]
    mov ecx, 5
    lea r8, [rsp + 24]
    call vm_hobj_get
    test eax, eax
    jz .wb_call
    lea rdi, [rsp + 24]
    call val_to_int
    mov [rsp + 96], rax
.wb_call:
    mov rdi, [rsp + 88]
    mov esi, [rsp + 96]
    call webgpu_create_buffer
    mov r15d, eax               ; buf_id
    test r15d, r15d
    js .wb_wrap
    mov eax, [rsp + 96]
    test eax, 0x40              ; GPUBufferUsage.UNIFORM
    jz .wb_chk_s
    mov [rel g_wgpu_ubuf_id], r15d
.wb_chk_s:
    test eax, 0x80              ; GPUBufferUsage.STORAGE
    jz .wb_wrap
    mov [rel g_wgpu_sbuf_id], r15d
.wb_wrap:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    imul rcx, rax, HOBJ_SIZE
    movsxd rdx, r15d
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rdx
    mov rdx, [rsp + 96]
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], rdx
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
    jmp .done

.wg_write_buf:
    cmp qword [rsp + 80], 3
    jb .done
    mov r15, [rsp + 72]
    cmp dword [r15 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov eax, [r15 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rcx, rax, HOBJ_SIZE
    mov r14d, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]    ; buf_id
    mov eax, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2]    ; usage
    test eax, 0x40
    jz .wwb_s
    mov [rel g_wgpu_ubuf_id], r14d
.wwb_s:
    test eax, 0x80
    jz .wwb_off
    mov [rel g_wgpu_sbuf_id], r14d
.wwb_off:
    lea rdi, [r15 + VAL_SIZE]
    call val_to_int
    mov [rsp + 88], rax         ; offset
    lea r8, [r15 + VAL_SIZE * 2]
    cmp dword [r8 + VAL_TYPE], JVT_BYTES
    je .wwb_bytes
    cmp dword [r8 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov eax, [r8 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rcx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_ARRAYBUF
    jz .done
    mov rdx, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
    mov rcx, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2]
    jmp .wwb_go
.wwb_bytes:
    mov rdx, [r8 + VAL_DATA]
    mov rcx, [r8 + VAL_LEN]
.wwb_go:
    mov edi, r14d
    mov rsi, [rsp + 88]
    call webgpu_write_buffer
    jmp .done

.wg_submit:
    cmp qword [rsp + 80], 1
    jb .done
    mov r15, [rsp + 72]
    cmp dword [r15 + VAL_TYPE], JVT_ARR
    je .wsub_arr
    cmp dword [r15 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov rdi, rbx
    mov esi, [r15 + VAL_DATA]
    call es_wgpu_exec_cmd
    jmp .done
.wsub_arr:
    mov r14d, [r15 + VAL_DATA]
    cmp r14d, [rbx + VM_ARRS_CAP]
    jae .done
    shl r14, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov eax, [r11 +  r14 + HARR_LEN]
    pop r11
    mov [rsp + 88], eax
    mov r14d, [r15 + VAL_DATA]  ; arr_id
    xor r15d, r15d
.wsub_l:
    cmp r15d, [rsp + 88]
    jae .done
    mov rdi, rbx
    mov esi, r14d
    mov edx, r15d
    mov rcx, rsp
    call vm_harr_get
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    jne .wsub_n
    mov rdi, rbx
    mov esi, [rsp + VAL_DATA]
    call es_wgpu_exec_cmd
.wsub_n:
    inc r15d
    jmp .wsub_l

.wg_ctx_cfg:
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rcx, rax, HOBJ_SIZE
    mov eax, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
    mov [rel g_wgpu_canvas_id], eax
    jmp .done

.wg_ctx_tex:
    mov r15d, [rel g_wgpu_canvas_id]
    test r12, r12
    jz .wct_mk
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .wct_mk
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .wct_mk
    imul rcx, rax, HOBJ_SIZE
    mov r15d, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
.wct_mk:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    imul rcx, rax, HOBJ_SIZE
    movsxd rdx, r15d
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rdx
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_createView]
    mov ecx, 10
    mov r8d, NFN_WGPU_TEX_VIEW
    call es_set_nfn_prop
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    mov qword [r13 + VAL_LEN], 0
    jmp .done

.wg_tex_view:
    mov r15d, [rel g_wgpu_canvas_id]
    test r12, r12
    jz .wtv_mk
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .wtv_mk
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .wtv_mk
    imul rcx, rax, HOBJ_SIZE
    mov r15d, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
.wtv_mk:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    imul rcx, rax, HOBJ_SIZE
    movsxd rdx, r15d
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rdx
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov [rsp + VAL_DATA], rdx
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_dunder_canvasId]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_set
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    mov qword [r13 + VAL_LEN], 0
    jmp .done

.wg_enc:
    mov r15d, [rel g_wgpu_cmd_next]
    and r15d, 15
    inc dword [rel g_wgpu_cmd_next]
    mov eax, r15d
    shl rax, 5
    lea r8, [rel g_wgpu_cmds]
    add r8, rax
    mov dword [r8 + WGCMD_KIND], 0
    mov dword [r8 + WGCMD_PIPE], -1
    mov eax, [rel g_wgpu_canvas_id]
    mov [r8 + WGCMD_CANVAS], eax
    mov dword [r8 + WGCMD_WX], 1
    mov dword [r8 + WGCMD_WY], 1
    mov dword [r8 + WGCMD_WZ], 1
    mov dword [r8 + WGCMD_DRAWN], 0
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    imul rcx, rax, HOBJ_SIZE
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r15
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_beginRenderPass]
    mov ecx, 15
    mov r8d, NFN_WGPU_BEGIN_RP
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_beginCompPass]
    mov ecx, 16
    mov r8d, NFN_WGPU_BEGIN_CP
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_finish]
    mov ecx, 6
    mov r8d, NFN_WGPU_FINISH
    call es_set_nfn_prop
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    mov qword [r13 + VAL_LEN], 0
    jmp .done

.wg_begin_rp:
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rcx, rax, HOBJ_SIZE
    mov r15, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA] ; slot (0..15)
    cmp r15, 16
    jae .done
    mov rax, r15
    shl rax, 5
    lea r8, [rel g_wgpu_cmds]
    add r8, rax
    mov dword [r8 + WGCMD_KIND], 1
    mov dword [r8 + WGCMD_DRAWN], 0
    mov eax, [rel g_wgpu_canvas_id]
    mov [r8 + WGCMD_CANVAS], eax
    ; Optional desc.colorAttachments[0].view.__canvasId
    cmp qword [rsp + 80], 1
    jb .wbr_mk
    mov r9, [rsp + 72]
    cmp dword [r9 + VAL_TYPE], JVT_HOBJ
    jne .wbr_mk
    mov rdi, rbx
    mov esi, [r9 + VAL_DATA]
    lea rdx, [rel s_colorAttach]
    mov ecx, 16
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .wbr_mk
    cmp dword [rsp + VAL_TYPE], JVT_ARR
    jne .wbr_mk
    mov rdi, rbx
    mov esi, [rsp + VAL_DATA]
    xor edx, edx
    lea rcx, [rsp + 24]
    call vm_harr_get
    cmp dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    jne .wbr_mk
    mov rdi, rbx
    mov esi, [rsp + 24 + VAL_DATA]
    lea rdx, [rel s_view_k]
    mov ecx, 4
    lea r8, [rsp + 48]
    call vm_hobj_get
    test eax, eax
    jz .wbr_mk
    cmp dword [rsp + 48 + VAL_TYPE], JVT_HOBJ
    jne .wbr_mk
    mov eax, [rsp + 48 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .wbr_mk
    imul rcx, rax, HOBJ_SIZE
    mov eax, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
    test eax, eax
    js .wbr_mk
    mov rcx, r15
    shl rcx, 5
    lea r8, [rel g_wgpu_cmds]
    mov [r8 + rcx + WGCMD_CANVAS], eax
.wbr_mk:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    imul rcx, rax, HOBJ_SIZE
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r15
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_setPipeline]
    mov ecx, 11
    mov r8d, NFN_WGPU_PASS_PIPE
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_draw]
    mov ecx, 4
    mov r8d, NFN_WGPU_RP_DRAW
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_end_k]
    mov ecx, 3
    mov r8d, NFN_WGPU_NOOP
    call es_set_nfn_prop
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    mov qword [r13 + VAL_LEN], 0
    jmp .done

.wg_begin_cp:
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rcx, rax, HOBJ_SIZE
    mov r15, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
    cmp r15, 16
    jae .done
    mov rax, r15
    shl rax, 5
    lea r8, [rel g_wgpu_cmds]
    add r8, rax
    mov dword [r8 + WGCMD_KIND], 2
    mov dword [r8 + WGCMD_DRAWN], 0
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    imul rcx, rax, HOBJ_SIZE
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r15
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_setPipeline]
    mov ecx, 11
    mov r8d, NFN_WGPU_PASS_PIPE
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_dispatchWg]
    mov ecx, 18
    mov r8d, NFN_WGPU_CP_DISP
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_end_k]
    mov ecx, 3
    mov r8d, NFN_WGPU_NOOP
    call es_set_nfn_prop
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    mov qword [r13 + VAL_LEN], 0
    jmp .done

.wg_finish:
    test r12, r12
    jz .done
    mov rdi, r13
    mov rsi, r12
    call val_copy
    jmp .done

.wg_pass_pipe:
    test r12, r12
    jz .done
    cmp qword [rsp + 80], 1
    jb .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rcx, rax, HOBJ_SIZE
    mov r15, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
    cmp r15, 16
    jae .done
    mov r9, [rsp + 72]
    cmp dword [r9 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov eax, [r9 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rcx, rax, HOBJ_SIZE
    mov edx, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
    shl r15, 5
    lea r8, [rel g_wgpu_cmds]
    mov [r8 + r15 + WGCMD_PIPE], edx
    jmp .done

.wg_rp_draw:
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rcx, rax, HOBJ_SIZE
    mov r15, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
    cmp r15, 16
    jae .done
    shl r15, 5
    lea r8, [rel g_wgpu_cmds]
    mov dword [r8 + r15 + WGCMD_DRAWN], 1
    jmp .done

.wg_cp_disp:
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rcx, rax, HOBJ_SIZE
    mov r15, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]
    cmp r15, 16
    jae .done
    shl r15, 5
    lea r14, [rel g_wgpu_cmds]
    add r14, r15
    mov dword [r14 + WGCMD_WX], 1
    mov dword [r14 + WGCMD_WY], 1
    mov dword [r14 + WGCMD_WZ], 1
    mov dword [r14 + WGCMD_DRAWN], 1
    mov r15, [rsp + 72]
    cmp qword [rsp + 80], 1
    jb .done
    mov rdi, r15
    call val_to_int
    mov [r14 + WGCMD_WX], eax
    cmp qword [rsp + 80], 2
    jb .done
    lea rdi, [r15 + VAL_SIZE]
    call val_to_int
    mov [r14 + WGCMD_WY], eax
    cmp qword [rsp + 80], 3
    jb .done
    lea rdi, [r15 + VAL_SIZE * 2]
    call val_to_int
    mov [r14 + WGCMD_WZ], eax
    jmp .done

.done:
    add rsp, 136
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; es_throw_err(rdi=vm, esi=ctor_obj_id, rdx=msg_ptr, rcx=msg_len)
; Throws a real Error/TypeError/SyntaxError/ReferenceError/RangeError object!
; ============================================================================
es_throw_err:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov r14, rcx

    cmp dword [rbx + VM_ERROR], 0
    jne .et_done
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .et_done
    mov r15d, eax
    imul rcx, rax, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_ERROR

    ; Pick error name string from ctor_obj_id
    lea r8, [rel s_Error]
    mov r9d, 5
    cmp r12d, OBJ_TYPEERROR_CTOR
    jne .et_c2
    lea r8, [rel s_TypeError]
    mov r9d, 9
    jmp .et_sn
.et_c2:
    cmp r12d, OBJ_RANGEERROR_CTOR
    jne .et_c3
    lea r8, [rel s_RangeError]
    mov r9d, 10
    jmp .et_sn
.et_c3:
    cmp r12d, OBJ_SYNTAXERR_CTOR
    jne .et_c4
    lea r8, [rel s_SyntaxError]
    mov r9d, 11
    jmp .et_sn
.et_c4:
    cmp r12d, OBJ_REFERROR_CTOR
    jne .et_sn
    lea r8, [rel s_ReferenceError]
    mov r9d, 14
.et_sn:
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], r8
    mov [rsp + VAL_LEN], r9
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_name]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set

    ; .message
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r14
    call vm_arena_strdup
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rax
    mov [rsp + VAL_LEN], r14
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_message]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_set

    ; .constructor = JVT_OBJ(ctor_obj_id)
    mov dword [rsp + VAL_TYPE], JVT_OBJ
    mov [rsp + VAL_DATA], r12
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_constructor]
    mov ecx, 11
    mov r8, rsp
    call vm_hobj_set

    ; __proto__ = Error.prototype
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_PROTO_ERR]
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set

    ; Set VM_THROW_VAL and VM_ERROR = 2
    mov dword [rbx + VM_THROW_VAL + VAL_TYPE], JVT_HOBJ
    mov [rbx + VM_THROW_VAL + VAL_DATA], r15
    mov qword [rbx + VM_THROW_VAL + VAL_LEN], 0
    mov rax, r14
    cmp rax, 63
    jbe .et_ml
    mov eax, 63
.et_ml:
    mov [rbx + VM_ERR_LEN], eax
    lea rdi, [rbx + VM_ERR_MSG]
    mov rsi, r13
    mov rdx, rax
    push rax
    call mem_copy
    pop rax
    mov byte [rbx + VM_ERR_MSG + rax], 0
    mov dword [rbx + VM_ERROR], 2
    ; Trace first 25 thrown errors when --trace-js is enabled
    cmp dword [rel g_js_trace], 0
    je .et_done
    cmp dword [rel g_es_throw_trace_cnt], 25
    jae .et_done
    inc dword [rel g_es_throw_trace_cnt]
    mov edi, 2
    lea rsi, [rel s_tr_throw]
    mov edx, 11
    call sys_write_all
    test r14, r14
    jz .et_tr_nl
    mov rdx, r14
    cmp rdx, 160
    jbe .et_tr_w
    mov edx, 160
.et_tr_w:
    mov edi, 2
    mov rsi, r13
    call sys_write_all
.et_tr_nl:
    mov edi, 2
    lea rsi, [rel s_tr_nl]
    mov edx, 1
    call sys_write_all
.et_done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal helper: es_sync_loc(rdi=vm)
; Lazily syncs g_loc_href from DOC_BASE_URL_PTR (which main.asm sets after js_vm_init).
; ============================================================================
es_sync_loc:
    cmp dword [rel g_loc_synced], 0
    jne .esl_done
    mov rax, [rdi + VM_DOC]
    test rax, rax
    jz .esl_done
    mov rdi, [rax + DOC_BASE_URL_PTR]
    test rdi, rdi
    jz .esl_done
    lea rsi, [rel s_empty]
    xor edx, edx
    lea rcx, [rel g_loc_href]
    mov r8d, 1020
    call url_resolve
    test rax, rax
    jle .esl_done
    mov [rel g_loc_href_len], eax
    lea rcx, [rel g_loc_href]
    mov byte [rcx + rax], 0
    mov dword [rel g_loc_synced], 1
.esl_done:
    ret

; ============================================================================
; Internal helper: es_resolve_href(rdi=rel_ptr, rsi=rel_len, rdx=out_buf, ecx=out_cap, r8=vm) -> rax=len
; Parses g_loc_href into a stack Url struct and resolves rel against it.
; ============================================================================
es_resolve_href:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, URL_SIZE + 16
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14d, ecx
    mov rdi, r8
    call es_sync_loc
    lea rdi, [rel g_loc_href]
    mov esi, [rel g_loc_href_len]
    mov rdx, rsp
    call url_parse
    test rax, rax
    js .erh_fail
    mov rdi, rsp
    mov rsi, rbx
    mov rdx, r12
    mov rcx, r13
    mov r8d, r14d
    call url_resolve
    jmp .erh_ret
.erh_fail:
    xor eax, eax
.erh_ret:
    add rsp, URL_SIZE + 16
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; es_exec_arr_ext(rdi=vm, rsi=pf, rdx=out_val) -> eax = 1 handled, 0 miss
; Full ES2022 Array.prototype.*: shift, unshift, splice, concat, indexOf,
; lastIndexOf, includes, find, findIndex, some, every, reduce, reduceRight,
; sort, reverse, flat, fill, at, toString
; ============================================================================
es_exec_arr_ext:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 128                ; [rsp..71]=cb_args[3], [rsp+72..95]=cb_ret, [rsp+96..]=locals
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, [r12 + PF_MPTR]
    mov r15, [r12 + PF_MLEN]

    mov eax, [r12 + PF_OBJ + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .miss
    mov [rsp + 96], eax         ; arr_id

    ; shift()
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_shift]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .a_unshift
    mov eax, [rsp + 96]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    lea r8, [r11 +  rax]
    pop r11
    mov ecx, [r8 + HARR_LEN]
    test ecx, ecx
    jz .handled
    mov r9, [r8 + HARR_DATA]
    mov rdi, r13
    mov rsi, r9
    call val_copy
    dec ecx
    mov [r8 + HARR_LEN], ecx
    xor edx, edx
.sh_l:
    cmp edx, ecx
    jae .handled
    imul r10, rdx, VAL_SIZE
    lea rdi, [r9 + r10]
    lea rsi, [r9 + r10 + VAL_SIZE]
    call val_copy
    inc edx
    jmp .sh_l

.a_unshift:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_unshift]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .a_splice
    mov r14, [r12 + PF_ARGC]    ; k
    test r14, r14
    jz .aun_ret
    ; Push k dummy elements to grow array, shift right by k, write args at 0..k-1
    mov rdi, rsp
    call val_set_null
    xor r15, r15
.aun_g:
    cmp r15, r14
    jae .aun_sh
    mov rdi, rbx
    mov esi, [rsp + 96]
    mov rdx, rsp
    call vm_harr_push
    inc r15
    jmp .aun_g
.aun_sh:
    mov eax, [rsp + 96]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov ecx, [r11 +  rax + HARR_LEN]
    pop r11
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r9, [r11 +  rax + HARR_DATA]
    pop r11
.aun_sl:
    cmp rcx, r14
    jbe .aun_w
    dec rcx
    mov rax, rcx
    sub rax, r14
    imul r10, rcx, VAL_SIZE
    imul r11, rax, VAL_SIZE
    lea rdi, [r9 + r10]
    lea rsi, [r9 + r11]
    call val_copy
    jmp .aun_sl
.aun_w:
    xor rcx, rcx
.aun_wl:
    cmp rcx, r14
    jae .aun_ret
    imul r10, rcx, VAL_SIZE
    lea rdi, [r9 + r10]
    lea rsi, [r12 + PF_ARGS + r10]
    call val_copy
    inc rcx
    jmp .aun_wl
.aun_ret:
    mov eax, [rsp + 96]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov eax, [r11 +  rax + HARR_LEN]
    pop r11
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .handled

.a_splice:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_splice]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .a_concat
    ; splice(start, deleteCount, ...items) -> returns removed array
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 100], eax        ; removed arr_id
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov eax, [rsp + 96]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r14d, [r11 +  rax + HARR_LEN] ; old_len
    pop r11
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    test rax, rax
    jns .sp_spos
    add rax, r14
    jns .sp_spos
    xor eax, eax
.sp_spos:
    cmp rax, r14
    cmova rax, r14
    mov [rsp + 104], rax        ; start
    mov r15, r14
    sub r15, rax                ; default del = old_len - start
    cmp qword [r12 + PF_ARGC], 2
    jb .sp_have_d
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    test rax, rax
    jns .sp_dpos
    xor eax, eax
.sp_dpos:
    cmp rax, r15
    cmovb r15, rax
.sp_have_d:
    mov [rsp + 112], r15        ; del_count
    ; Collect removed elements [start .. start+del)
    xor ecx, ecx
.sp_rm:
    cmp rcx, r15
    jae .sp_rebuild
    push rcx
    mov edx, [rsp + 8 + 104]
    add edx, ecx
    mov rdi, rbx
    mov esi, [rsp + 8 + 96]
    lea rcx, [rsp + 8]
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 8 + 100]
    lea rdx, [rsp + 8]
    call vm_harr_push
    pop rcx
    inc rcx
    jmp .sp_rm
.sp_rebuild:
    ; Build temp array: [0..start) + inserted items + [start+del..old_len)
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 120], eax        ; tmp_arr
    xor ecx, ecx
.sp_pre:
    cmp rcx, [rsp + 104]
    jae .sp_ins
    push rcx
    mov rdi, rbx
    mov esi, [rsp + 8 + 96]
    mov edx, ecx
    lea rcx, [rsp + 8]
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 8 + 120]
    lea rdx, [rsp + 8]
    call vm_harr_push
    pop rcx
    inc rcx
    jmp .sp_pre
.sp_ins:
    mov ecx, 2
.sp_il:
    cmp rcx, [r12 + PF_ARGC]
    jae .sp_post
    push rcx
    imul rax, rcx, VAL_SIZE
    mov rdi, rbx
    mov esi, [rsp + 8 + 120]
    lea rdx, [r12 + PF_ARGS + rax]
    call vm_harr_push
    pop rcx
    inc rcx
    jmp .sp_il
.sp_post:
    mov rcx, [rsp + 104]
    add rcx, [rsp + 112]
.sp_pl:
    cmp ecx, r14d
    jae .sp_swap
    push rcx
    mov rdi, rbx
    mov esi, [rsp + 8 + 96]
    mov edx, ecx
    lea rcx, [rsp + 8]
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 8 + 120]
    lea rdx, [rsp + 8]
    call vm_harr_push
    pop rcx
    inc rcx
    jmp .sp_pl
.sp_swap:
    ; Swap descriptor fields from tmp_arr into original arr_id!
    mov eax, [rsp + 96]
    shl rax, 5
    mov ecx, [rsp + 120]
    shl rcx, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov edx, [r11 +  rcx + HARR_LEN]
    pop r11
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov [r11 +  rax + HARR_LEN], edx
    pop r11
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov edx, [r11 +  rcx + HARR_CAP]
    pop r11
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov [r11 +  rax + HARR_CAP], edx
    pop r11
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov rdx, [r11 +  rcx + HARR_DATA]
    pop r11
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov [r11 +  rax + HARR_DATA], rdx
    pop r11
    jmp .handled

.a_concat:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_concat]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .a_indexof
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 100], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    ; Push elements of self
    mov eax, [rsp + 96]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r14d, [r11 +  rax + HARR_LEN]
    pop r11
    xor ecx, ecx
.ac_s:
    cmp ecx, r14d
    jae .ac_args
    push rcx
    mov rdi, rbx
    mov esi, [rsp + 8 + 96]
    mov edx, ecx
    lea rcx, [rsp + 8]
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 8 + 100]
    lea rdx, [rsp + 8]
    call vm_harr_push
    pop rcx
    inc ecx
    jmp .ac_s
.ac_args:
    xor r14, r14
.ac_al:
    cmp r14, [r12 + PF_ARGC]
    jae .handled
    imul rax, r14, VAL_SIZE
    cmp dword [r12 + PF_ARGS + rax + VAL_TYPE], JVT_ARR
    jne .ac_one
    mov r15d, [r12 + PF_ARGS + rax + VAL_DATA]
    shl r15, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r8d, [r11 +  r15 + HARR_LEN]
    pop r11
    shr r15, 5
    xor ecx, ecx
.ac_sub:
    cmp ecx, r8d
    jae .ac_an
    push rcx
    push r8
    mov rdi, rbx
    mov esi, r15d
    mov edx, ecx
    lea rcx, [rsp + 16]
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 16 + 100]
    lea rdx, [rsp + 16]
    call vm_harr_push
    pop r8
    pop rcx
    inc ecx
    jmp .ac_sub
.ac_one:
    mov rdi, rbx
    mov esi, [rsp + 100]
    lea rdx, [r12 + PF_ARGS + rax]
    call vm_harr_push
.ac_an:
    inc r14
    jmp .ac_al

.a_indexof:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_indexOf]
    mov ecx, 7
    call str_eq
    test eax, eax
    jnz .do_idxof
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_includes]
    mov ecx, 8
    call str_eq
    test eax, eax
    jnz .do_incl
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_lastIndexOf]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .a_find
    ; lastIndexOf
    mov rax, -1
    cmp qword [r12 + PF_ARGC], 1
    jb .ai_ret_i
    mov ecx, [rsp + 96]
    shl rcx, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r14d, [r11 +  rcx + HARR_LEN]
    pop r11
.ali_l:
    test r14d, r14d
    jz .ai_neg
    dec r14d
    mov rdi, rbx
    mov esi, [rsp + 96]
    mov edx, r14d
    mov rcx, rsp
    call vm_harr_get
    mov rdi, rsp
    lea rsi, [r12 + PF_ARGS]
    call vm_val_strict_eq
    test eax, eax
    jz .ali_l
    mov eax, r14d
    jmp .ai_ret_i
.do_idxof:
    xor r15d, r15d              ; mode 0 = indexOf
    jmp .aio_go
.do_incl:
    mov r15d, 1                 ; mode 1 = includes
.aio_go:
    cmp qword [r12 + PF_ARGC], 1
    jb .aio_nf
    xor r14d, r14d
    cmp qword [r12 + PF_ARGC], 2
    jb .aio_l
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    test rax, rax
    js .aio_l
    mov r14d, eax
.aio_l:
    mov eax, [rsp + 96]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    cmp r14d, [r11 +  rax + HARR_LEN]
    pop r11
    jae .aio_nf
    mov rdi, rbx
    mov esi, [rsp + 96]
    mov edx, r14d
    mov rcx, rsp
    call vm_harr_get
    mov rdi, rsp
    lea rsi, [r12 + PF_ARGS]
    call vm_val_strict_eq
    test eax, eax
    jnz .aio_f
    inc r14d
    jmp .aio_l
.aio_f:
    test r15d, r15d
    jnz .aio_true
    mov eax, r14d
    jmp .ai_ret_i
.aio_true:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov qword [r13 + VAL_DATA], 1
    jmp .handled
.aio_nf:
    test r15d, r15d
    jz .ai_neg
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov qword [r13 + VAL_DATA], 0
    jmp .handled
.ai_neg:
    mov rax, -1
.ai_ret_i:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .handled

.a_find:
    ; find (0), findIndex (1), some (2), every (3)
    xor eax, eax
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_find]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .af_m0
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_findIndex]
    mov ecx, 9
    call str_eq
    test eax, eax
    jnz .af_m1
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_some]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .af_m2
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_every]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .a_reduce
    mov dword [rsp + 100], 3
    jmp .af_run
.af_m0: mov dword [rsp + 100], 0
        jmp .af_run
.af_m1: mov dword [rsp + 100], 1
        jmp .af_run
.af_m2: mov dword [rsp + 100], 2
.af_run:
    ; Set default return value
    mov eax, [rsp + 100]
    cmp eax, 1
    jne .af_d2
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov qword [r13 + VAL_DATA], -1
    jmp .af_chk
.af_d2:
    cmp eax, 2
    jb .af_chk
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    xor ecx, ecx
    cmp eax, 3
    sete cl                     ; every defaults to true, some to false
    mov [r13 + VAL_DATA], rcx
.af_chk:
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    xor r15d, r15d
.af_l:
    mov eax, [rsp + 96]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    cmp r15d, [r11 +  rax + HARR_LEN]
    pop r11
    jae .handled
    mov rdi, rbx
    mov esi, [rsp + 96]
    mov edx, r15d
    mov rcx, rsp
    call vm_harr_get
    mov dword [rsp + VAL_SIZE + VAL_TYPE], JVT_INT
    mov [rsp + VAL_SIZE + VAL_DATA], r15
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    xor edx, edx
    mov rcx, rsp
    mov r8d, 2
    lea r9, [rsp + 72]
    call js_call_val
    cmp dword [rbx + VM_ERROR], 0
    jne .handled
    lea rdi, [rsp + 72]
    call val_is_truthy
    mov ecx, [rsp + 100]
    cmp ecx, 3
    je .af_ev
    test eax, eax
    jz .af_n
    test ecx, ecx
    jz .af_hit_v
    cmp ecx, 1
    je .af_hit_i
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov qword [r13 + VAL_DATA], 1
    jmp .handled
.af_hit_v:
    mov rdi, r13
    mov rsi, rsp
    call val_copy
    jmp .handled
.af_hit_i:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], r15
    jmp .handled
.af_ev:
    test eax, eax
    jnz .af_n
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov qword [r13 + VAL_DATA], 0
    jmp .handled
.af_n:
    inc r15d
    jmp .af_l

.a_reduce:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_reduce]
    mov ecx, 6
    call str_eq
    test eax, eax
    jnz .ared_l
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_reduceRight]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .a_sort
    ; reduceRight
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov eax, [rsp + 96]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r15d, [r11 +  rax + HARR_LEN]
    pop r11
    cmp qword [r12 + PF_ARGC], 2
    jae .arr_init
    test r15d, r15d
    jz .handled
    dec r15d
    mov rdi, rbx
    mov esi, [rsp + 96]
    mov edx, r15d
    mov rcx, r13
    call vm_harr_get
    jmp .arr_loop
.arr_init:
    mov rdi, r13
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    call val_copy
.arr_loop:
    test r15d, r15d
    jz .handled
    dec r15d
    mov rdi, rsp
    mov rsi, r13
    call val_copy
    mov rdi, rbx
    mov esi, [rsp + 96]
    mov edx, r15d
    lea rcx, [rsp + VAL_SIZE]
    call vm_harr_get
    mov dword [rsp + VAL_SIZE*2 + VAL_TYPE], JVT_INT
    mov [rsp + VAL_SIZE*2 + VAL_DATA], r15
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    xor edx, edx
    mov rcx, rsp
    mov r8d, 3
    mov r9, r13
    call js_call_val
    cmp dword [rbx + VM_ERROR], 0
    jne .handled
    jmp .arr_loop

.ared_l:
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    xor r15d, r15d
    cmp qword [r12 + PF_ARGC], 2
    jae .arl_init
    mov eax, [rsp + 96]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    cmp dword [r11 +  rax + HARR_LEN], 0
    pop r11
    je .handled
    mov rdi, rbx
    mov esi, [rsp + 96]
    xor edx, edx
    mov rcx, r13
    call vm_harr_get
    mov r15d, 1
    jmp .arl_loop
.arl_init:
    mov rdi, r13
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    call val_copy
.arl_loop:
    mov eax, [rsp + 96]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    cmp r15d, [r11 +  rax + HARR_LEN]
    pop r11
    jae .handled
    mov rdi, rsp
    mov rsi, r13
    call val_copy
    mov rdi, rbx
    mov esi, [rsp + 96]
    mov edx, r15d
    lea rcx, [rsp + VAL_SIZE]
    call vm_harr_get
    mov dword [rsp + VAL_SIZE*2 + VAL_TYPE], JVT_INT
    mov [rsp + VAL_SIZE*2 + VAL_DATA], r15
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    xor edx, edx
    mov rcx, rsp
    mov r8d, 3
    mov r9, r13
    call js_call_val
    cmp dword [rbx + VM_ERROR], 0
    jne .handled
    inc r15d
    jmp .arl_loop

.a_sort:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_sort]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .a_reverse
    ; Stable O(N log N) bottom-up iterative merge sort (ES2019 spec-compliant!)
    mov rdi, r13
    lea rsi, [r12 + PF_OBJ]
    call val_copy
    mov eax, [rsp + 96]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r14d, [r11 +  rax + HARR_LEN]
    pop r11
    cmp r14d, 2
    jb .handled
    ; Allocate temporary buffer: r14d * VAL_SIZE bytes
    mov eax, r14d
    imul rsi, rax, VAL_SIZE
    mov rdi, rbx
    call vm_arena_alloc
    test rax, rax
    jz .handled
    ; Save locals on stack:
    ; [rsp+0]  = tmp_buf (8)
    ; [rsp+8]  = width (4), left (4)
    ; [rsp+16] = mid (4), right (4)
    ; [rsp+24] = i (4), j (4)
    ; [rsp+32] = k (4), n (4)
    ; Note: outer frame offsets shift by +40 while pushed!
    sub rsp, 40
    mov [rsp + 0], rax          ; tmp_buf
    mov dword [rsp + 8], 1      ; width = 1
    mov [rsp + 36], r14d        ; n
.ms_width:
    mov eax, [rsp + 8]          ; width
    cmp eax, [rsp + 36]
    jae .ms_done
    mov dword [rsp + 12], 0     ; left = 0
.ms_left:
    mov eax, [rsp + 12]         ; left
    mov ecx, [rsp + 8]          ; width
    add eax, ecx                ; mid = left + width
    cmp eax, [rsp + 36]
    jae .ms_next_w              ; if left + width >= n, single run left -> already sorted!
    mov [rsp + 16], eax         ; mid
    add eax, ecx                ; right = mid + width
    cmp eax, [rsp + 36]
    jbe .ms_r_ok
    mov eax, [rsp + 36]
.ms_r_ok:
    mov [rsp + 20], eax         ; right
    mov eax, [rsp + 12]
    mov [rsp + 24], eax         ; i = left
    mov [rsp + 32], eax         ; k = left
    mov eax, [rsp + 16]
    mov [rsp + 28], eax         ; j = mid
.ms_merge:
    mov eax, [rsp + 24]         ; i
    cmp eax, [rsp + 16]         ; i < mid?
    jae .ms_tail_j
    mov ecx, [rsp + 28]         ; j
    cmp ecx, [rsp + 20]         ; j < right?
    jae .ms_tail_i
    ; Load arr[i] -> outer [rsp] ([rsp+40]) and arr[j] -> outer [rsp+VAL_SIZE] ([rsp+40+VAL_SIZE])
    mov rdi, rbx
    mov esi, [rsp + 40 + 96]
    mov edx, eax
    lea rcx, [rsp + 40]
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 40 + 96]
    mov edx, [rsp + 28]
    lea rcx, [rsp + 40 + VAL_SIZE]
    call vm_harr_get
    ; Compare arr[i] vs arr[j] -> take arr[j] ONLY if cmp(arr[i], arr[j]) > 0 (stable!)
    cmp qword [r12 + PF_ARGC], 1
    jb .ms_def_cmp
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    xor edx, edx
    lea rcx, [rsp + 40]
    mov r8d, 2
    lea r9, [rsp + 40 + 72]
    call js_call_val
    lea rdi, [rsp + 40 + 72]
    call val_to_f64
    xorpd xmm1, xmm1
    ucomisd xmm0, xmm1
    ja .ms_take_j
    jmp .ms_take_i
.ms_def_cmp:
    mov rdi, rbx
    lea rsi, [rsp + 40]
    lea rdx, [rsp + 40 + 72]
    lea rcx, [rsp + 40 + 80]
    call val_to_str
    mov rdi, rbx
    lea rsi, [rsp + 40 + VAL_SIZE]
    lea rdx, [rsp + 40 + 88]
    lea rcx, [rsp + 40 + 112]
    call val_to_str
    mov r8, [rsp + 40 + 72]
    mov r9, [rsp + 40 + 88]
    mov r10, [rsp + 40 + 80]
    cmp r10, [rsp + 40 + 112]
    cmova r10, [rsp + 40 + 112]
    xor ecx, ecx
.ms_scmp:
    cmp rcx, r10
    jae .ms_slen
    mov al, [r8 + rcx]
    cmp al, [r9 + rcx]
    ja .ms_take_j
    jb .ms_take_i
    inc rcx
    jmp .ms_scmp
.ms_slen:
    mov rax, [rsp + 40 + 80]
    cmp rax, [rsp + 40 + 112]
    ja .ms_take_j
.ms_take_i:
    mov eax, [rsp + 32]         ; k
    imul rdi, rax, VAL_SIZE
    add rdi, [rsp + 0]
    lea rsi, [rsp + 40]
    call val_copy
    inc dword [rsp + 24]        ; i++
    inc dword [rsp + 32]        ; k++
    jmp .ms_merge
.ms_take_j:
    mov eax, [rsp + 32]         ; k
    imul rdi, rax, VAL_SIZE
    add rdi, [rsp + 0]
    lea rsi, [rsp + 40 + VAL_SIZE]
    call val_copy
    inc dword [rsp + 28]        ; j++
    inc dword [rsp + 32]        ; k++
    jmp .ms_merge
.ms_tail_i:
    mov eax, [rsp + 24]
    cmp eax, [rsp + 16]
    jae .ms_copy_back
    mov rdi, rbx
    mov esi, [rsp + 40 + 96]
    mov edx, eax
    lea rcx, [rsp + 40]
    call vm_harr_get
    mov eax, [rsp + 32]
    imul rdi, rax, VAL_SIZE
    add rdi, [rsp + 0]
    lea rsi, [rsp + 40]
    call val_copy
    inc dword [rsp + 24]
    inc dword [rsp + 32]
    jmp .ms_tail_i
.ms_tail_j:
    mov eax, [rsp + 28]
    cmp eax, [rsp + 20]
    jae .ms_copy_back
    mov rdi, rbx
    mov esi, [rsp + 40 + 96]
    mov edx, eax
    lea rcx, [rsp + 40]
    call vm_harr_get
    mov eax, [rsp + 32]
    imul rdi, rax, VAL_SIZE
    add rdi, [rsp + 0]
    lea rsi, [rsp + 40]
    call val_copy
    inc dword [rsp + 28]
    inc dword [rsp + 32]
    jmp .ms_tail_j
.ms_copy_back:
    mov eax, [rsp + 12]         ; idx = left
    mov [rsp + 24], eax
.ms_cb_l:
    mov eax, [rsp + 24]
    cmp eax, [rsp + 20]         ; < right
    jae .ms_next_l
    imul rcx, rax, VAL_SIZE
    add rcx, [rsp + 0]
    mov rdi, rbx
    mov esi, [rsp + 40 + 96]
    mov edx, eax
    call vm_harr_set
    inc dword [rsp + 24]
    jmp .ms_cb_l
.ms_next_l:
    mov eax, [rsp + 8]
    shl eax, 1
    add [rsp + 12], eax         ; left += 2 * width
    jmp .ms_left
.ms_next_w:
    shl dword [rsp + 8], 1      ; width *= 2
    jmp .ms_width
.ms_done:
    add rsp, 40
    jmp .handled

.a_reverse:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_reverse]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .a_flat
    mov rdi, r13
    lea rsi, [r12 + PF_OBJ]
    call val_copy
    mov eax, [rsp + 96]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r14d, [r11 +  rax + HARR_LEN]
    pop r11
    cmp r14d, 2
    jb .handled
    xor ecx, ecx
    dec r14d
.arev_l:
    cmp ecx, r14d
    jae .handled
    push rcx
    mov rdi, rbx
    mov esi, [rsp + 8 + 96]
    mov edx, ecx
    lea rcx, [rsp + 8]
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 8 + 96]
    mov edx, r14d
    lea rcx, [rsp + 8 + VAL_SIZE]
    call vm_harr_get
    mov rdx, [rsp]
    mov rdi, rbx
    mov esi, [rsp + 8 + 96]
    lea rcx, [rsp + 8 + VAL_SIZE]
    call vm_harr_set
    mov rdi, rbx
    mov esi, [rsp + 8 + 96]
    mov edx, r14d
    lea rcx, [rsp + 8]
    call vm_harr_set
    pop rcx
    inc ecx
    dec r14d
    jmp .arev_l

.a_flat:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_flat]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .a_fill
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 100], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    mov eax, [rsp + 96]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r14d, [r11 +  rax + HARR_LEN]
    pop r11
    xor r15d, r15d
.afl_l:
    cmp r15d, r14d
    jae .handled
    mov rdi, rbx
    mov esi, [rsp + 96]
    mov edx, r15d
    mov rcx, rsp
    call vm_harr_get
    cmp dword [rsp + VAL_TYPE], JVT_ARR
    jne .afl_one
    mov eax, [rsp + VAL_DATA]
    mov [rsp + 104], eax
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r8d, [r11 +  rax + HARR_LEN]
    pop r11
    xor ecx, ecx
.afl_sub:
    cmp ecx, r8d
    jae .afl_n
    push rcx
    push r8
    mov rdi, rbx
    mov esi, [rsp + 16 + 104]
    mov edx, ecx
    lea rcx, [rsp + 16 + VAL_SIZE]
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 16 + 100]
    lea rdx, [rsp + 16 + VAL_SIZE]
    call vm_harr_push
    pop r8
    pop rcx
    inc ecx
    jmp .afl_sub
.afl_one:
    mov rdi, rbx
    mov esi, [rsp + 100]
    mov rdx, rsp
    call vm_harr_push
.afl_n:
    inc r15d
    jmp .afl_l

.a_fill:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_fill]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .a_at
    mov rdi, r13
    lea rsi, [r12 + PF_OBJ]
    call val_copy
    mov eax, [rsp + 96]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r14d, [r11 +  rax + HARR_LEN]
    pop r11
    xor r15, r15
    mov [rsp + 104], r14
    cmp qword [r12 + PF_ARGC], 2
    jb .afi_go
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    test rax, rax
    jns .afi_s
    add rax, r14
    jns .afi_s
    xor eax, eax
.afi_s:
    mov r15, rax
    cmp qword [r12 + PF_ARGC], 3
    jb .afi_go
    lea rdi, [r12 + PF_ARGS + VAL_SIZE*2]
    call val_to_int
    test rax, rax
    jns .afi_e
    add rax, r14
    jns .afi_e
    xor eax, eax
.afi_e:
    cmp rax, r14
    cmova rax, r14
    mov [rsp + 104], rax
.afi_go:
    mov rdi, rsp
    call val_set_null
    cmp qword [r12 + PF_ARGC], 1
    jb .afi_l
    mov rdi, rsp
    lea rsi, [r12 + PF_ARGS]
    call val_copy
.afi_l:
    cmp r15, [rsp + 104]
    jae .handled
    mov rdi, rbx
    mov esi, [rsp + 96]
    mov edx, r15d
    mov rcx, rsp
    call vm_harr_set
    inc r15
    jmp .afi_l

.a_at:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_at]
    mov ecx, 2
    call str_eq
    test eax, eax
    jz .a_tostring
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    mov ecx, [rsp + 96]
    shl rcx, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov edx, [r11 +  rcx + HARR_LEN]
    pop r11
    test rax, rax
    jns .aat_ok
    add rax, rdx
.aat_ok:
    mov rdi, rbx
    mov esi, [rsp + 96]
    mov rdx, rax
    mov rcx, r13
    call vm_harr_get
    jmp .handled

.a_tostring:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_toString]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .miss
    mov rdi, rbx
    mov esi, [rsp + 96]
    lea rdx, [rel s_comma]
    mov ecx, 1
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call vm_harr_join
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov rax, [rsp]
    mov [r13 + VAL_DATA], rax
    mov rax, [rsp + 8]
    mov [r13 + VAL_LEN], rax

.handled:
    mov eax, 1
    jmp .ret
.miss:
    xor eax, eax
.ret:
    add rsp, 128
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; es_exec_str_ext(rdi=vm, rsi=pf, rdx=out_val) -> eax = 1 handled, 0 miss
; Full ES2022 String.prototype.*: substring, substr, lastIndexOf, includes,
; startsWith, endsWith, trimStart, trimEnd, replaceAll, search, repeat,
; padStart, padEnd, concat, at, toString, valueOf
; ============================================================================
es_exec_str_ext:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, [r12 + PF_MPTR]
    mov r15, [r12 + PF_MLEN]

    ; substring(a, b)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_substring]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .s_substr
    mov r8, [r12 + PF_OBJ + VAL_LEN]
    xor r9, r9
    mov r10, r8
    cmp qword [r12 + PF_ARGC], 1
    jb .ssub_go
    push r8
    push r10
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    pop r10
    pop r8
    test rax, rax
    jns .ssub_a
    xor eax, eax
.ssub_a:
    cmp rax, r8
    cmova rax, r8
    mov r9, rax
    cmp qword [r12 + PF_ARGC], 2
    jb .ssub_go
    push r8
    push r9
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    pop r9
    pop r8
    test rax, rax
    jns .ssub_b
    xor eax, eax
.ssub_b:
    cmp rax, r8
    cmova rax, r8
    mov r10, rax
.ssub_go:
    cmp r9, r10
    jbe .ssub_ok
    xchg r9, r10
.ssub_ok:
    mov rdx, r10
    sub rdx, r9
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    add rsi, r9
    push rdx
    mov rdi, rbx
    call vm_arena_strdup
    pop rcx
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], rcx
    jmp .handled

.s_substr:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_substr]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .s_incl
    mov r8, [r12 + PF_OBJ + VAL_LEN]
    xor r9, r9
    mov r10, r8
    cmp qword [r12 + PF_ARGC], 1
    jb .sbs_go
    push r8
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    pop r8
    test rax, rax
    jns .sbs_s
    add rax, r8
    jns .sbs_s
    xor eax, eax
.sbs_s:
    cmp rax, r8
    cmova rax, r8
    mov r9, rax
    mov r10, r8
    sub r10, r9
    cmp qword [r12 + PF_ARGC], 2
    jb .sbs_go
    push r8
    push r9
    push r10
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    pop r10
    pop r9
    pop r8
    test rax, rax
    jns .sbs_l
    xor eax, eax
.sbs_l:
    cmp rax, r10
    cmovb r10, rax
.sbs_go:
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    add rsi, r9
    mov rdx, r10
    push r10
    mov rdi, rbx
    call vm_arena_strdup
    pop rcx
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], rcx
    jmp .handled

.s_incl:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_includes]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .s_starts
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .s_ret_b
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [r12 + PF_OBJ + VAL_DATA]
    mov rsi, [r12 + PF_OBJ + VAL_LEN]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    call str_find_substr
    test rax, rax
    setns al
    movzx eax, al
    jmp .s_ret_b

.s_starts:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_startsWith]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .s_ends
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .s_ret_b
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rcx, [rsp + 8]
    cmp rcx, [r12 + PF_OBJ + VAL_LEN]
    ja .s_ret_b0
    mov rdi, [r12 + PF_OBJ + VAL_DATA]
    mov rsi, rcx
    mov rdx, [rsp]
    call str_eq
    jmp .s_ret_b

.s_ends:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_endsWith]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .s_lastio
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .s_ret_b
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rcx, [rsp + 8]
    mov r8, [r12 + PF_OBJ + VAL_LEN]
    cmp rcx, r8
    ja .s_ret_b0
    mov rdi, [r12 + PF_OBJ + VAL_DATA]
    add rdi, r8
    sub rdi, rcx
    mov rsi, rcx
    mov rdx, [rsp]
    call str_eq
    jmp .s_ret_b

.s_ret_b0:
    xor eax, eax
.s_ret_b:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled

.s_lastio:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_lastIndexOf]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .s_trims
    mov rax, -1
    cmp qword [r12 + PF_ARGC], 1
    jb .slio_r
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov r8, [r12 + PF_OBJ + VAL_LEN]
    mov r9, [rsp + 8]
    cmp r9, r8
    ja .slio_neg
    mov r10, r8
    sub r10, r9
.slio_l:
    mov rdi, [r12 + PF_OBJ + VAL_DATA]
    add rdi, r10
    mov rsi, r9
    mov rdx, [rsp]
    mov rcx, r9
    push r9
    push r10
    call str_eq
    pop r10
    pop r9
    test eax, eax
    jnz .slio_hit
    test r10, r10
    jz .slio_neg
    dec r10
    jmp .slio_l
.slio_hit:
    mov rax, r10
    jmp .slio_r
.slio_neg:
    mov rax, -1
.slio_r:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .handled

.s_trims:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_trimStart]
    mov ecx, 9
    call str_eq
    test eax, eax
    jnz .do_trims
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_trimLeft]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .s_trime
.do_trims:
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    mov rdx, [r12 + PF_OBJ + VAL_LEN]
.ts_l:
    test rdx, rdx
    jz .ts_d
    cmp byte [rsi], ' '
    ja .ts_d
    inc rsi
    dec rdx
    jmp .ts_l
.ts_d:
    push rdx
    mov rdi, rbx
    call vm_arena_strdup
    pop rcx
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], rcx
    jmp .handled

.s_trime:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_trimEnd]
    mov ecx, 7
    call str_eq
    test eax, eax
    jnz .do_trime
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_trimRight]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .s_replall
.do_trime:
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    mov rdx, [r12 + PF_OBJ + VAL_LEN]
.te_l:
    test rdx, rdx
    jz .ts_d
    cmp byte [rsi + rdx - 1], ' '
    ja .ts_d
    dec rdx
    jmp .te_l

.s_replall:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_replaceAll]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .s_repeat
    cmp qword [r12 + PF_ARGC], 2
    jb .s_self
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]              ; needle
    lea rcx, [rsp + 8]          ; nlen
    call val_to_str
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp + 16]         ; repl
    lea rcx, [rsp + 24]         ; rlen
    call val_to_str
    cmp qword [rsp + 8], 0
    je .s_self
    lea r14, [r12 + PF_SCRATCH]
    xor r15, r15                ; out_len
    mov r8, [r12 + PF_OBJ + VAL_DATA]
    mov r9, [r12 + PF_OBJ + VAL_LEN]
.ra_l:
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
    js .ra_tail
    ; Copy prefix [r8..r8+rax]
    mov rdx, rax
    mov rcx, 1020
    sub rcx, r15
    cmp rdx, rcx
    cmova rdx, rcx
    push rax
    push r8
    push r9
    lea rdi, [r14 + r15]
    mov rsi, r8
    push rdx
    call mem_copy
    pop rdx
    add r15, rdx
    ; Copy repl
    mov rdx, [rsp + 24 + 24]
    mov rcx, 1020
    sub rcx, r15
    cmp rdx, rcx
    cmova rdx, rcx
    lea rdi, [r14 + r15]
    mov rsi, [rsp + 24 + 16]
    push rdx
    call mem_copy
    pop rdx
    add r15, rdx
    pop r9
    pop r8
    pop rax
    add rax, [rsp + 8]
    add r8, rax
    sub r9, rax
    jmp .ra_l
.ra_tail:
    mov rdx, r9
    mov rcx, 1020
    sub rcx, r15
    cmp rdx, rcx
    cmova rdx, rcx
    lea rdi, [r14 + r15]
    mov rsi, r8
    push rdx
    call mem_copy
    pop rdx
    add r15, rdx
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    call vm_arena_strdup
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r15
    jmp .handled

.s_repeat:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_repeat]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .s_pad
    xor r8, r8
    cmp qword [r12 + PF_ARGC], 1
    jb .srp_a
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    test rax, rax
    js .srp_a
    cmp rax, 1024
    jbe .srp_ok
    mov eax, 1024
.srp_ok:
    mov r8, rax
.srp_a:
    mov r9, [r12 + PF_OBJ + VAL_LEN]
    mov rsi, r8
    imul rsi, r9
    mov [rsp + 32], rsi
    inc rsi
    push r8
    push r9
    mov rdi, rbx
    call vm_arena_alloc
    pop r9
    pop r8
    test rax, rax
    jz .handled
    mov r14, rax
    xor r10, r10
.srp_l:
    test r8, r8
    jz .srp_d
    push r8
    push r9
    push r10
    lea rdi, [r14 + r10]
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    mov rdx, r9
    call mem_copy
    pop r10
    pop r9
    pop r8
    add r10, r9
    dec r8
    jmp .srp_l
.srp_d:
    mov byte [r14 + r10], 0
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], r14
    mov [r13 + VAL_LEN], r10
    jmp .handled

.s_pad:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_padStart]
    mov ecx, 8
    call str_eq
    test eax, eax
    jnz .spad_s
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_padEnd]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .s_concat
    mov dword [rsp + 40], 1     ; is_end = 1
    jmp .spad_go
.spad_s:
    mov dword [rsp + 40], 0     ; is_end = 0
.spad_go:
    cmp qword [r12 + PF_ARGC], 1
    jb .s_self
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    cmp rax, [r12 + PF_OBJ + VAL_LEN]
    jle .s_self
    cmp rax, 1020
    jbe .spad_tl
    mov eax, 1020
.spad_tl:
    mov r14, rax                ; target_len
    lea rax, [rel s_sp]
    mov [rsp], rax
    mov qword [rsp + 8], 1
    cmp qword [r12 + PF_ARGC], 2
    jb .spad_mk
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    cmp qword [rsp + 8], 0
    je .s_self
.spad_mk:
    mov rdi, rbx
    lea rsi, [r14 + 1]
    call vm_arena_alloc
    test rax, rax
    jz .handled
    mov r15, rax                ; out_buf
    mov r8, r14
    sub r8, [r12 + PF_OBJ + VAL_LEN] ; pad_needed
    cmp dword [rsp + 40], 0
    jne .spad_end_fill
    ; padStart: fill [0..r8), then copy orig at [r8..r14)
    xor r9, r9
.sps_l:
    cmp r9, r8
    jae .sps_cp
    mov rax, r9
    xor edx, edx
    div qword [rsp + 8]
    mov rcx, [rsp]
    mov cl, [rcx + rdx]
    mov [r15 + r9], cl
    inc r9
    jmp .sps_l
.sps_cp:
    lea rdi, [r15 + r8]
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    mov rdx, [r12 + PF_OBJ + VAL_LEN]
    call mem_copy
    jmp .spad_fin
.spad_end_fill:
    mov rdi, r15
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    mov rdx, [r12 + PF_OBJ + VAL_LEN]
    call mem_copy
    mov r9, [r12 + PF_OBJ + VAL_LEN]
    xor r10, r10
.spe_l:
    cmp r9, r14
    jae .spad_fin
    mov rax, r10
    xor edx, edx
    div qword [rsp + 8]
    mov rcx, [rsp]
    mov cl, [rcx + rdx]
    mov [r15 + r9], cl
    inc r9
    inc r10
    jmp .spe_l
.spad_fin:
    mov byte [r15 + r14], 0
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], r15
    mov [r13 + VAL_LEN], r14
    jmp .handled

.s_concat:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_concat]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .s_search
    lea r14, [r12 + PF_SCRATCH]
    mov rdx, [r12 + PF_OBJ + VAL_LEN]
    cmp rdx, 1020
    jbe .sc_0
    mov rdx, 1020
.sc_0:
    mov r15, rdx
    mov rdi, r14
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    call mem_copy
    xor ecx, ecx
.sc_l:
    cmp rcx, [r12 + PF_ARGC]
    jae .sc_d
    push rcx
    imul rax, rcx, VAL_SIZE
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + rax]
    lea rdx, [rsp + 8]
    lea rcx, [rsp + 16]
    call val_to_str
    mov rdx, [rsp + 16]
    mov rcx, 1020
    sub rcx, r15
    cmp rdx, rcx
    cmova rdx, rcx
    lea rdi, [r14 + r15]
    mov rsi, [rsp + 8]
    push rdx
    call mem_copy
    pop rdx
    add r15, rdx
    pop rcx
    inc rcx
    jmp .sc_l
.sc_d:
    mov rdi, rbx
    mov rsi, r14
    mov rdx, r15
    call vm_arena_strdup
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r15
    jmp .handled

.s_search:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_search]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .s_at
    mov rax, -1
    cmp qword [r12 + PF_ARGC], 1
    jb .sse_r
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_HOBJ
    jne .sse_str
    mov ecx, [r12 + PF_ARGS + VAL_DATA]
    imul rdx, rcx, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rdx + HOBJ_FLAGS], OBJF_REGEXP
    jz .sse_str
    mov rdi, [rbx + VM_OBJS_OFF + rdx + HOBJ_EXTRA]
    mov esi, [rbx + VM_OBJS_OFF + rdx + HOBJ_EXTRA2]
    mov rdx, [rbx + VM_OBJS_OFF + rdx + HOBJ_EXTRA2]
    shr rdx, 32
    mov rcx, [r12 + PF_OBJ + VAL_DATA]
    mov r8d, [r12 + PF_OBJ + VAL_LEN]
    lea r9, [rsp]
    lea rax, [rsp + 8]
    push rax
    call regex_find
    add rsp, 8
    test eax, eax
    jz .sse_neg
    mov eax, [rsp]
    jmp .sse_r
.sse_str:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [r12 + PF_OBJ + VAL_DATA]
    mov rsi, [r12 + PF_OBJ + VAL_LEN]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    call str_find_substr
    jmp .sse_r
.sse_neg:
    mov rax, -1
.sse_r:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    jmp .handled

.s_at:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_at]
    mov ecx, 2
    call str_eq
    test eax, eax
    jz .s_tos
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    mov r8, [r12 + PF_OBJ + VAL_LEN]
    test rax, rax
    jns .sat_ok
    add rax, r8
.sat_ok:
    cmp rax, r8
    jae .handled
    mov rsi, [r12 + PF_OBJ + VAL_DATA]
    add rsi, rax
    mov edx, 1
    mov rdi, rbx
    call vm_arena_strdup
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 1
    jmp .handled

.s_tos:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_toString]
    mov ecx, 8
    call str_eq
    test eax, eax
    jnz .s_self
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_valueOf]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .miss
.s_self:
    mov rdi, r13
    lea rsi, [r12 + PF_OBJ]
    call val_copy

.handled:
    mov eax, 1
    jmp .ret
.miss:
    xor eax, eax
.ret:
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; es_exec_num_method(rdi=vm, rsi=pf, rdx=out_val)
; Supports num.toString(radix 2..36) (CRITICAL for React 18's b.toString(36)!)
; and num.toFixed(n)
; ============================================================================
es_exec_num_method:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 96
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_toString]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .chk_fixed

    mov r14, 10                 ; default radix 10
    cmp qword [r12 + PF_ARGC], 1
    jb .do_base
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    cmp rax, 2
    jl .do_base
    cmp rax, 36
    jg .do_base
    mov r14, rax
.do_base:
    cmp r14, 10
    jne .non10
    ; Base 10 -> reuse val_to_str
    mov rdi, rbx
    lea rsi, [r12 + PF_OBJ]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov rax, [rsp]
    mov [r13 + VAL_DATA], rax
    mov rax, [rsp + 8]
    mov [r13 + VAL_LEN], rax
    jmp .done

.non10:
    lea rdi, [r12 + PF_OBJ]
    call val_to_int
    lea r8, [rsp + 80]
    mov byte [r8], 0
    xor r9d, r9d                ; neg = 0
    test rax, rax
    jns .b_pos
    mov r9d, 1
    neg rax
.b_pos:
    test rax, rax
    jnz .b_l
    dec r8
    mov byte [r8], '0'
    jmp .b_sign
.b_l:
    test rax, rax
    jz .b_sign
    xor edx, edx
    div r14
    lea rcx, [rel s_base36_digits]
    mov dl, [rcx + rdx]
    dec r8
    mov [r8], dl
    jmp .b_l
.b_sign:
    test r9d, r9d
    jz .b_dup
    dec r8
    mov byte [r8], '-'
.b_dup:
    lea rdx, [rsp + 80]
    sub rdx, r8
    push rdx
    mov rdi, rbx
    mov rsi, r8
    call vm_arena_strdup
    pop rcx
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], rcx
    jmp .done

.chk_fixed:
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel s_toFixed]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .done
    ; Simple toFixed(n) via scaled integer formatting
    xor r14d, r14d
    cmp qword [r12 + PF_ARGC], 1
    jb .tf_go
    lea rdi, [r12 + PF_ARGS]
    call val_to_int
    cmp rax, 0
    jl .tf_go
    cmp rax, 6
    jle .tf_ok
    mov eax, 6
.tf_ok:
    mov r14d, eax
.tf_go:
    lea rdi, [r12 + PF_OBJ]
    call val_to_f64
    mov rcx, 1
    mov edx, r14d
.tf_p10:
    test edx, edx
    jz .tf_sc
    imul rcx, 10
    dec edx
    jmp .tf_p10
.tf_sc:
    cvtsi2sd xmm1, rcx
    mulsd xmm0, xmm1
    cvtsd2si rax, xmm0
    lea r8, [rsp + 16]
    xor r9, r9
    test rax, rax
    jns .tf_pos
    mov byte [r8], '-'
    inc r9
    neg rax
.tf_pos:
    xor edx, edx
    div rcx                     ; rax = int part, rdx = frac part
    push rdx
    mov rdi, rax
    lea rsi, [r8 + r9]
    call i64_to_dec
    add r9, rax
    pop rdx
    test r14d, r14d
    jz .tf_fin
    mov byte [r8 + r9], '.'
    inc r9
    ; Format r14d zero-padded digits of rdx
    mov ecx, r14d
    lea r10, [r8 + r9]
    add r10, rcx
.tf_fl:
    test ecx, ecx
    jz .tf_fd
    mov rax, rdx
    xor edx, edx
    mov r11d, 10
    div r11
    add dl, '0'
    dec r10
    mov [r10], dl
    mov rdx, rax
    dec ecx
    jmp .tf_fl
.tf_fd:
    add r9, r14
.tf_fin:
    mov rdi, rbx
    mov rsi, r8
    mov rdx, r9
    call vm_arena_strdup
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r9

.done:
    add rsp, 96
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; FULL DOM TREE & EVENT SYSTEM
;   es_doc_get_prop, es_doc_method, es_dom_get_prop, es_dom_set_prop,
;   es_dom_method, es_add_ev_listener, es_remove_ev_listener, es_dispatch_event
; ============================================================================

; Internal: dom_insert_before_raw(rdi=doc, esi=parent, edx=new_node, ecx=ref_node)
; Handles NODE_FRAGMENT (inserts all children of fragment), detaches new_node from old parent!
dom_insert_before_raw:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                ; doc
    mov r12d, esi               ; parent
    mov r13d, edx               ; new_node
    mov r14d, ecx               ; ref_node (-1 => append at end)

    mov r15, [rbx + DOC_NODES_PTR]
    movsxd rax, r13d
    shl rax, 7
    cmp dword [r15 + rax + NODE_TYPE], NODE_FRAGMENT
    jne .single_node

    ; Move all children of fragment into parent before ref_node
    mov ecx, [r15 + rax + NODE_FIRST_CHILD]
.frag_l:
    test ecx, ecx
    js .frag_done
    movsxd r8, ecx
    shl r8, 7
    mov r9d, [r15 + r8 + NODE_NEXT_SIBLING]
    push r9
    mov rdi, rbx
    mov esi, r12d
    mov edx, ecx
    mov ecx, r14d
    call dom_insert_before_raw
    pop rcx
    jmp .frag_l
.frag_done:
    movsxd rax, r13d
    shl rax, 7
    mov dword [r15 + rax + NODE_FIRST_CHILD], -1
    mov dword [r15 + rax + NODE_LAST_CHILD], -1
    jmp .done

.single_node:
    ; Guard against no-op self-insert (insertBefore(x, x)) or cycle (insertBefore(parent, ...))
    cmp r13d, r14d
    je .done
    cmp r13d, r12d
    je .done
    ; If new_node already has a parent, detach it first
    mov esi, [r15 + rax + NODE_PARENT]
    test esi, esi
    js .do_ins
    mov rdi, rbx
    mov edx, r13d
    call dom_remove_child
.do_ins:
    test r14d, r14d
    js .append_end
    ; Insert r13d right before r14d in r12d's child list
    movsxd r8, r12d
    shl r8, 7
    lea r8, [r15 + r8]          ; parent*
    movsxd r9, r13d
    shl r9, 7
    lea r9, [r15 + r9]          ; new*
    mov eax, [r8 + NODE_FIRST_CHILD]
    cmp eax, r14d
    jne .find_prev
    ; Insert at head
    mov [r9 + NODE_PARENT], r12d
    mov [r9 + NODE_NEXT_SIBLING], eax
    mov [r8 + NODE_FIRST_CHILD], r13d
    jmp .done
.find_prev:
    test eax, eax
    js .append_end
    movsxd r10, eax
    shl r10, 7
    mov ecx, [r15 + r10 + NODE_NEXT_SIBLING]
    cmp ecx, r14d
    je .link_after
    mov eax, ecx
    jmp .find_prev
.link_after:
    mov [r9 + NODE_PARENT], r12d
    mov [r9 + NODE_NEXT_SIBLING], r14d
    mov [r15 + r10 + NODE_NEXT_SIBLING], r13d
    jmp .done
.append_end:
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    call dom_append_child
.done:
    mov dword [rbx + DOC_DIRTY], 1
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Internal: dom_clone_node_rec(rdi=doc, esi=src_idx, edx=deep) -> eax = new_node_idx
dom_clone_node_rec:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov r14, [rbx + DOC_NODES_PTR]
    movsxd rax, r12d
    shl rax, 7
    mov esi, [r14 + rax + NODE_TYPE]
    mov edx, [r14 + rax + NODE_TAG_ID]
    mov rdi, rbx
    call dom_create_node
    test eax, eax
    js .done
    mov r15d, eax               ; new_idx
    ; Copy text ptr/len & copy attributes
    movsxd r8, r12d
    shl r8, 7
    movsxd r9, r15d
    shl r9, 7
    mov rcx, [r14 + r8 + NODE_TEXT_PTR]
    mov [r14 + r9 + NODE_TEXT_PTR], rcx
    mov ecx, [r14 + r8 + NODE_TEXT_LEN]
    mov [r14 + r9 + NODE_TEXT_LEN], ecx
    mov ecx, [r14 + r8 + NODE_FLAGS]
    and ecx, NFLAG_IS_SVG
    or [r14 + r9 + NODE_FLAGS], ecx
    ; Clone attributes
    mov ecx, [r14 + r8 + NODE_FIRST_ATTR]
.ca_l:
    test ecx, ecx
    js .chk_deep
    mov r10, [rbx + DOC_ATTRS_PTR]
    movsxd r11, ecx
    shl r11, 5
    mov eax, [r10 + r11 + ATTR_NEXT]
    push rax
    mov rdi, rbx
    mov esi, r15d
    mov rdx, [r10 + r11 + ATTR_NAME_PTR]
    mov ecx, [r10 + r11 + ATTR_NAME_LEN]
    mov r8, [r10 + r11 + ATTR_VAL_PTR]
    mov r9d, [r10 + r11 + ATTR_VAL_LEN]
    call dom_set_attr
    pop rcx
    jmp .ca_l
.chk_deep:
    test r13d, r13d
    jz .ret_new
    movsxd r8, r12d
    shl r8, 7
    mov ecx, [r14 + r8 + NODE_FIRST_CHILD]
.cd_l:
    test ecx, ecx
    js .ret_new
    movsxd r10, ecx
    shl r10, 7
    mov eax, [r14 + r10 + NODE_NEXT_SIBLING]
    push rax
    mov rdi, rbx
    mov esi, ecx
    mov edx, 1
    call dom_clone_node_rec
    test eax, eax
    js .cd_n
    mov rdi, rbx
    mov esi, r15d
    mov edx, eax
    call dom_append_child
.cd_n:
    pop rcx
    jmp .cd_l
.ret_new:
    mov eax, r15d
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Exported: es_dom_insert_before(rdi=vm, esi=parent_idx, edx=new_node_idx, ecx=ref_node_idx)
; Inserts new_node (or all children of a NODE_FRAGMENT, emptying the fragment)
; into parent before ref_node (-1 => append at end), and triggers es_ce_on_connect
; on every inserted node when parent is not a NODE_FRAGMENT.
es_dom_insert_before:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                ; vm
    mov r12d, esi               ; parent
    mov r13d, edx               ; new_node
    mov r14d, ecx               ; ref_node (-1 = append at end)
    mov r8, [rbx + VM_DOC]
    test r12d, r12d
    js .done
    cmp r12d, [r8 + DOC_NODE_COUNT]
    jae .done
    test r13d, r13d
    js .done
    cmp r13d, [r8 + DOC_NODE_COUNT]
    jae .done
    mov r15, [r8 + DOC_NODES_PTR]
    movsxd rax, r13d
    shl rax, 7
    cmp dword [r15 + rax + NODE_TYPE], NODE_FRAGMENT
    jne .single

    ; W3C DOM §4.2.4 atomic 2-pass DocumentFragment insertion:
    ; Pass 1: Move ALL children of fragment into parent BEFORE firing any JS connectedCallback!
    ; (Prevents connectedCallback reparenting siblings from corrupting the fragment list into a cycle!)
    sub rsp, 2064               ; [rsp..2047] = int32 moved[512], [rsp+2048] = moved_cnt
    mov dword [rsp + 2048], 0
    mov ecx, [r15 + rax + NODE_FIRST_CHILD]
    mov dword [r15 + rax + NODE_FIRST_CHILD], -1
    mov dword [r15 + rax + NODE_LAST_CHILD], -1
.frag_move:
    test ecx, ecx
    js .frag_moved
    mov r8, [rbx + VM_DOC]
    mov r15, [r8 + DOC_NODES_PTR]
    movsxd r9, ecx
    shl r9, 7
    mov r10d, [r15 + r9 + NODE_NEXT_SIBLING]
    mov dword [r15 + r9 + NODE_PARENT], -1
    mov dword [r15 + r9 + NODE_NEXT_SIBLING], -1
    mov eax, [rsp + 2048]
    cmp eax, 512
    jae .frag_no_rec
    mov [rsp + rax*4], ecx
    inc dword [rsp + 2048]
.frag_no_rec:
    push r10
    mov rdi, r8
    mov esi, r12d
    mov edx, ecx
    mov ecx, r14d
    call dom_insert_before_raw
    pop rcx
    jmp .frag_move
.frag_moved:
    mov r8, [rbx + VM_DOC]
    mov dword [r8 + DOC_DIRTY], 1
    ; Pass 2: Fire Custom Element upgrade + connectedCallback unless parent is a plain non-ShadowRoot fragment
    mov r15, [r8 + DOC_NODES_PTR]
    movsxd r9, r12d
    shl r9, 7
    cmp dword [r15 + r9 + NODE_TYPE], NODE_FRAGMENT
    jne .frag_ce_pass
    mov rdi, r8
    mov esi, r12d
    call dom_get_shadow_host
    test eax, eax
    js .frag_cleanup
.frag_ce_pass:
    xor r14d, r14d
.frag_ce_l:
    cmp r14d, [rsp + 2048]
    jae .frag_cleanup
    cmp dword [rel g_js_timed_out], 0
    jne .frag_cleanup
    mov rdi, rbx
    mov esi, [rsp + r14*4]
    call es_ce_on_connect
    inc r14d
    jmp .frag_ce_l
.frag_cleanup:
    add rsp, 2064
    jmp .done

.single:
    mov rdi, r8
    mov esi, r12d
    mov edx, r13d
    mov ecx, r14d
    call dom_insert_before_raw
    mov r8, [rbx + VM_DOC]
    mov r15, [r8 + DOC_NODES_PTR]
    movsxd r9, r12d
    shl r9, 7
    cmp dword [r15 + r9 + NODE_TYPE], NODE_FRAGMENT
    jne .single_ce
    mov rdi, r8
    mov esi, r12d
    call dom_get_shadow_host
    test eax, eax
    js .done
.single_ce:
    mov rdi, rbx
    mov esi, r13d
    call es_ce_on_connect
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Internal: _es_ce_upgrade_tree(rdi=vm, esi=node_idx)
; Upgrades node and all its descendants without firing connectedCallback (for importNode).
_es_ce_upgrade_tree:
    cmp dword [rel g_ce_count], 0
    je .ret_fast
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12d, esi
    mov rdi, rbx
    mov esi, r12d
    call es_ce_upgrade_if_defined
    mov r8, [rbx + VM_DOC]
    cmp r12d, [r8 + DOC_NODE_COUNT]
    jae .done
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    mov r13d, [r9 + rcx + NODE_FIRST_CHILD]
.l:
    test r13d, r13d
    js .done
    mov rdi, rbx
    mov esi, r13d
    call _es_ce_upgrade_tree
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, r13d
    shl rcx, 7
    mov r13d, [r9 + rcx + NODE_NEXT_SIBLING]
    jmp .l
.done:
    pop r13
    pop r12
    pop rbx
.ret_fast:
    ret

; Exported: es_template_get_frag(rdi=vm, esi=tpl_node_idx) -> eax = NODE_FRAGMENT idx (or -1)
; Lazily creates a cached NODE_FRAGMENT stored on tpl's expando "_tfrag" and
; moves any direct children of <template> into that fragment.
es_template_get_frag:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 32                 ; [rsp..23]=tmp_val
    mov rbx, rdi
    mov r12d, esi
    mov rdi, rbx
    mov esi, r12d
    call vm_get_node_expando
    test eax, eax
    js .fail
    mov r13d, eax               ; expando HOBJ id
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_tfrag]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .create_frag
    cmp dword [rsp + VAL_TYPE], JVT_NODE
    jne .create_frag
    mov r14d, [rsp + VAL_DATA]
    jmp .adopt_children

.create_frag:
    mov rdi, [rbx + VM_DOC]
    mov esi, NODE_FRAGMENT
    xor edx, edx
    call dom_create_node
    test eax, eax
    js .fail
    mov r14d, eax
    mov dword [rsp + VAL_TYPE], JVT_NODE
    mov [rsp + VAL_DATA], r14
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_tfrag]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set

.adopt_children:
    ; If <template> currently has direct children (e.g. from initial HTML parse),
    ; move them into the fragment r14d.
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r12d
    shl rax, 7
    mov ecx, [r9 + rax + NODE_FIRST_CHILD]
    test ecx, ecx
    js .ok
    mov dword [r9 + rax + NODE_FIRST_CHILD], -1
    mov dword [r9 + rax + NODE_LAST_CHILD], -1
.mv_l:
    test ecx, ecx
    js .ok
    movsxd r10, ecx
    shl r10, 7
    mov r11d, [r9 + r10 + NODE_NEXT_SIBLING]
    mov dword [r9 + r10 + NODE_PARENT], -1
    mov dword [r9 + r10 + NODE_NEXT_SIBLING], -1
    push r11
    mov rdi, r8
    mov esi, r14d
    mov edx, ecx
    call dom_append_child
    pop rcx
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    jmp .mv_l
.ok:
    mov eax, r14d
    jmp .ret
.fail:
    mov eax, -1
.ret:
    add rsp, 32
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Internal: _es_clone_node_with_tpl(rdi=vm, esi=src_idx, edx=deep) -> eax = new_node_idx
; Like dom_clone_node_rec, and when deep!=0 on TAG_TEMPLATE also clones cached "_tfrag".
_es_clone_node_with_tpl:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 32
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    mov edx, r13d
    call dom_clone_node_rec
    test eax, eax
    js .done
    mov r14d, eax
    test r13d, r13d
    jz .ret_new
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    cmp dword [r9 + rcx + NODE_TAG_ID], TAG_TEMPLATE
    jne .ret_new
    ; Check if source <template> has a cached _tfrag
    mov rdi, rbx
    mov esi, r12d
    call vm_get_node_expando
    test eax, eax
    js .ret_new
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_tfrag]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .ret_new
    cmp dword [rsp + VAL_TYPE], JVT_NODE
    jne .ret_new
    mov rdi, [rbx + VM_DOC]
    mov esi, [rsp + VAL_DATA]
    mov edx, 1
    call dom_clone_node_rec
    test eax, eax
    js .ret_new
    mov [rsp + 24], eax
    mov rdi, rbx
    mov esi, r14d
    call vm_get_node_expando
    test eax, eax
    js .ret_new
    mov dword [rsp + VAL_TYPE], JVT_NODE
    mov ecx, [rsp + 24]
    mov [rsp + VAL_DATA], rcx
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_tfrag]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set
.ret_new:
    mov eax, r14d
.done:
    add rsp, 32
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; es_doc_get_prop(rdi=vm, rsi=name_ptr, rdx=name_len, rcx=out_val) -> eax=1/0
es_doc_get_prop:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx

    ; document.all -> distinct HTMLAllCollection object (never === undefined!)
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel s_mm_doc_all]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .dg_ntype
    mov dword [r14 + VAL_TYPE], JVT_OBJ
    mov qword [r14 + VAL_DATA], OBJ_DOC_ALL
    jmp .hit
.dg_ntype:
    ; document.nodeType -> 9
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel s_nodeType]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .dg_hidden
    mov dword [r14 + VAL_TYPE], JVT_INT
    mov qword [r14 + VAL_DATA], 9
    jmp .hit
.dg_hidden:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel s_doc_hidden]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .dg_vis
    mov dword [r14 + VAL_TYPE], JVT_BOOL
    mov qword [r14 + VAL_DATA], 0
    jmp .hit
.dg_vis:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel s_doc_visState]
    mov ecx, 15
    call str_eq
    test eax, eax
    jz .dg_el
    mov dword [r14 + VAL_TYPE], JVT_STR
    lea rax, [rel s_doc_visible]
    mov [r14 + VAL_DATA], rax
    mov qword [r14 + VAL_LEN], 7
    jmp .hit
.dg_el:
    ; document.documentElement -> first TAG_HTML or node 0
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel s_docElement]
    mov ecx, 15
    call str_eq
    test eax, eax
    jz .dg_head
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    xor ecx, ecx
.dge_l:
    cmp ecx, [r8 + DOC_NODE_COUNT]
    jae .dge_0
    mov rax, rcx
    shl rax, 7
    cmp dword [r9 + rax + NODE_TAG_ID], TAG_HTML
    je .dge_f
    inc ecx
    jmp .dge_l
.dge_0:
    xor ecx, ecx
.dge_f:
    mov dword [r14 + VAL_TYPE], JVT_NODE
    mov [r14 + VAL_DATA], rcx
    jmp .hit
.dg_head:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel s_head]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .dg_rs
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    xor ecx, ecx
.dgh_l:
    cmp ecx, [r8 + DOC_NODE_COUNT]
    jae .dge_0
    mov rax, rcx
    shl rax, 7
    cmp dword [r9 + rax + NODE_TAG_ID], TAG_HEAD
    je .dge_f
    inc ecx
    jmp .dgh_l
.dg_rs:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel s_readyState]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .dg_dv
    mov dword [r14 + VAL_TYPE], JVT_STR
    mov eax, [rbx + VM_READY_STATE]
    cmp eax, 1
    jb .dg_rs_load
    je .dg_rs_inter
    lea rax, [rel s_complete]
    mov [r14 + VAL_DATA], rax
    mov qword [r14 + VAL_LEN], 8
    jmp .hit
.dg_rs_load:
    lea rax, [rel s_loading]
    mov [r14 + VAL_DATA], rax
    mov qword [r14 + VAL_LEN], 7
    jmp .hit
.dg_rs_inter:
    lea rax, [rel s_interactive]
    mov [r14 + VAL_DATA], rax
    mov qword [r14 + VAL_LEN], 11
    jmp .hit
.dg_dv:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel s_implementation]
    mov ecx, 14
    call str_eq
    test eax, eax
    jz .dg_dv2
    mov dword [r14 + VAL_TYPE], JVT_HOBJ
    mov eax, [rel g_doc_impl_hobj]
    mov [r14 + VAL_DATA], rax
    mov qword [r14 + VAL_LEN], 0
    jmp .hit
.dg_dv2:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel s_defaultView]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .dg_loc
    mov dword [r14 + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_WINDOW_OBJ]
    mov [r14 + VAL_DATA], rax
    jmp .hit
.dg_loc:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel s_location]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .dg_ae
    mov dword [r14 + VAL_TYPE], JVT_OBJ
    mov qword [r14 + VAL_DATA], OBJ_LOCATION_NS
    jmp .hit
.dg_ae:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel s_activeElement]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .dg_exp
    mov r8, [rbx + VM_DOC]
    mov eax, [r8 + DOC_BODY_NODE]
    test eax, eax
    js .dg_null
    mov dword [r14 + VAL_TYPE], JVT_NODE
    mov [r14 + VAL_DATA], rax
    jmp .hit
.dg_null:
    mov rdi, r14
    call val_set_js_null
    jmp .hit
.dg_exp:
    ; Fallback to document expando HOBJ (React 18 / htmx attach properties to document!)
    mov rdi, rbx
    mov esi, [rbx + VM_DOC_OBJ]
    mov rdx, r12
    mov rcx, r13
    mov r8, r14
    call vm_hobj_get
    test eax, eax
    jnz .hit
    ; Feature detection for standard Document methods as properties (`if (document.getElementById)`, etc.)
    %macro CHK_DOC_MPROP 2
        mov rdi, r12
        mov rsi, r13
        lea rdx, [rel %1]
        mov ecx, %2
        call str_eq
        test eax, eax
        jnz .dg_ret_mfn
    %endmacro
    CHK_DOC_MPROP s_getElementById, 14
    CHK_DOC_MPROP s_createElement, 13
    CHK_DOC_MPROP s_createElNS, 15
    CHK_DOC_MPROP s_createTextNode, 14
    CHK_DOC_MPROP s_createComment, 13
    CHK_DOC_MPROP s_createDocFrag, 22
    CHK_DOC_MPROP s_querySelector, 13
    CHK_DOC_MPROP s_querySelectorAll, 16
    CHK_DOC_MPROP s_getElsByTag, 20
    CHK_DOC_MPROP s_getElsByCls, 22
    CHK_DOC_MPROP s_addEventListener, 16
    CHK_DOC_MPROP s_removeEvLst, 19
    CHK_DOC_MPROP s_dispatchEvent, 13
    CHK_DOC_MPROP s_importNode, 10
    CHK_DOC_MPROP s_adoptNode, 9
    CHK_DOC_MPROP s_createEvent, 11
    CHK_DOC_MPROP s_contains, 8
    xor eax, eax
    jmp .ret
.dg_ret_mfn:
    mov dword [r14 + VAL_TYPE], JVT_NATIVE_FN
    mov qword [r14 + VAL_DATA], NFN_NOOP
    mov qword [r14 + VAL_LEN], 0
.hit:
    mov eax, 1
.ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; es_doc_method(rdi=vm, rsi=pf, rdx=out_val) -> eax=1/0
; Handles createTextNode, createComment, createDocumentFragment, createElementNS,
; createEvent, getElementsByTagName, getElementsByClassName, contains,
; removeEventListener, dispatchEvent
es_doc_method:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, [r12 + PF_MPTR]
    mov r15, [r12 + PF_MLEN]

    ; createTextNode(s)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_createTextNode]
    mov ecx, 14
    call str_eq
    test eax, eax
    jnz .dm_text
    ; createComment(s)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_createComment]
    mov ecx, 13
    call str_eq
    test eax, eax
    jnz .dm_comment
    ; createDocumentFragment()
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_createDocFrag]
    mov ecx, 22
    call str_eq
    test eax, eax
    jnz .dm_frag
    ; createTreeWalker(root, whatToShow, filter)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_createTW]
    mov ecx, 16
    call str_eq
    test eax, eax
    jnz .dm_tw
    ; createElementNS(ns, tag)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_createElNS]
    mov ecx, 15
    call str_eq
    test eax, eax
    jnz .dm_elns
    ; createEvent(type)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_createEvent]
    mov ecx, 11
    call str_eq
    test eax, eax
    jnz .dm_crev
    ; getElementsByTagName(tag)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_getElsByTag]
    mov ecx, 20
    call str_eq
    test eax, eax
    jnz .dm_bytag
    ; getElementsByClassName(cls)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_getElsByCls]
    mov ecx, 22
    call str_eq
    test eax, eax
    jnz .dm_bycls
    ; document.removeEventListener(type, fn, opts)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_removeEvLst]
    mov ecx, 19
    call str_eq
    test eax, eax
    jnz .dm_remlst
    ; document.dispatchEvent(ev)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_dispatchEvent]
    mov ecx, 13
    call str_eq
    test eax, eax
    jnz .dm_disp
    ; document.importNode(node, deep)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_importNode]
    mov ecx, 10
    call str_eq
    test eax, eax
    jnz .dm_import
    ; document.adoptNode(node)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_adoptNode]
    mov ecx, 9
    call str_eq
    test eax, eax
    jnz .dm_adopt
    ; document.contains(node)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_contains]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .miss
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .dm_cb
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NODE
    sete al
.dm_cb:
    mov [r13 + VAL_DATA], rax
    jmp .handled

.dm_text:
    mov r14d, NODE_TEXT
    jmp .dm_tc
.dm_comment:
    mov r14d, NODE_COMMENT
.dm_tc:
    mov rdi, [rbx + VM_DOC]
    mov esi, r14d
    xor edx, edx
    call dom_create_node
    test rax, rax
    js .handled
    mov r15, rax
    cmp qword [r12 + PF_ARGC], 1
    jb .dm_tret
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov r8, [rbx + VM_DOC]
    lea rdi, [r8 + DOC_ARENA]
    mov rsi, [rsp]
    mov rdx, [rsp + 8]
    call arena_strdup
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    mov rcx, r15
    shl rcx, 7
    mov [r9 + rcx + NODE_TEXT_PTR], rax
    mov eax, [rsp + 8]
    mov [r9 + rcx + NODE_TEXT_LEN], eax
.dm_tret:
    mov dword [r13 + VAL_TYPE], JVT_NODE
    mov [r13 + VAL_DATA], r15
    jmp .handled

.dm_frag:
    mov rdi, [rbx + VM_DOC]
    mov esi, NODE_FRAGMENT
    xor edx, edx
    call dom_create_node
    test rax, rax
    js .handled
    mov dword [r13 + VAL_TYPE], JVT_NODE
    mov [r13 + VAL_DATA], rax
    jmp .handled

.dm_tw:
    ; document.createTreeWalker(root, whatToShow=0xFFFFFFFF, filter=null)
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .handled
    mov r14d, eax               ; tw HOBJ id
    ; Link __proto__ = g_proto_tw
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rel g_proto_tw]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
    ; root & currentNode
    mov dword [rsp + VAL_TYPE], JVT_NODE
    mov qword [rsp + VAL_DATA], 0
    mov qword [rsp + VAL_LEN], 0
    cmp qword [r12 + PF_ARGC], 1
    jb .dmtw_set_rc
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NODE
    jne .dmtw_set_rc
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    mov [rsp + VAL_DATA], rax
.dmtw_set_rc:
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_root_k]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_currentNode]
    mov ecx, 11
    mov r8, rsp
    call vm_hobj_set
    ; whatToShow (default 0xFFFFFFFF)
    mov rax, 0xFFFFFFFF
    mov [rsp + VAL_DATA], rax
    cmp qword [r12 + PF_ARGC], 2
    jb .dmtw_set_w
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_to_int
    mov [rsp + VAL_DATA], rax
.dmtw_set_w:
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_whatToShow]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_set
    ; filter (optional)
    cmp qword [r12 + PF_ARGC], 3
    jb .dmtw_ret
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_filter]
    mov ecx, 6
    lea r8, [r12 + PF_ARGS + VAL_SIZE * 2]
    call vm_hobj_set
.dmtw_ret:
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    mov qword [r13 + VAL_LEN], 0
    jmp .handled

.dm_import:
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NODE
    jne .handled
    xor edx, edx
    cmp qword [r12 + PF_ARGC], 2
    jb .dmi_go
    lea rdi, [r12 + PF_ARGS + VAL_SIZE]
    call val_is_truthy
    mov edx, eax
.dmi_go:
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    call _es_clone_node_with_tpl
    test eax, eax
    js .handled
    mov r14d, eax
    mov rdi, rbx
    mov esi, r14d
    call _es_ce_upgrade_tree
    mov dword [r13 + VAL_TYPE], JVT_NODE
    mov [r13 + VAL_DATA], r14
    jmp .handled

.dm_adopt:
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NODE
    jne .handled
    mov r14d, [r12 + PF_ARGS + VAL_DATA]
    mov r8, [rbx + VM_DOC]
    cmp r14d, [r8 + DOC_NODE_COUNT]
    jae .dma_ret
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, r14d
    shl rcx, 7
    mov esi, [r9 + rcx + NODE_PARENT]
    test esi, esi
    js .dma_ret
    mov rdi, r8
    mov edx, r14d
    call dom_remove_child
    mov rdi, rbx
    mov esi, r14d
    call es_ce_on_disconnect
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
.dma_ret:
    mov rdi, r13
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    jmp .handled

.dm_elns:
    cmp qword [r12 + PF_ARGC], 2
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call dom_tag_from_name
    mov [rsp + 16], eax         ; save tag_id
    mov edx, eax
    mov rdi, [rbx + VM_DOC]
    mov esi, NODE_ELEMENT
    call dom_create_node
    test rax, rax
    js .handled
    mov r14d, eax               ; new node_idx
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, r14d
    shl rcx, 7
    cmp dword [rsp + 16], TAG_SVG
    jne .elns_chk_unk
    or dword [r9 + rcx + NODE_FLAGS], NFLAG_IS_SVG
    jmp .elns_ret
.elns_chk_unk:
    cmp dword [rsp + 16], TAG_UNKNOWN
    jne .elns_ret
    ; Preserve SVG/custom tag name ("path", "g", "circle", "rect", "defs", etc.) in NODE_TEXT_PTR!
    push rcx
    mov rdi, r8
    mov rsi, [rsp + 8]
    mov rdx, [rsp + 16]
    call arena_strdup
    pop rcx
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    mov [r9 + rcx + NODE_TEXT_PTR], rax
    mov eax, [rsp + 8]
    mov [r9 + rcx + NODE_TEXT_LEN], eax
.elns_ret:
    mov dword [r13 + VAL_TYPE], JVT_NODE
    mov [r13 + VAL_DATA], r14
    jmp .handled

.dm_crev:
    mov rdi, rbx
    call vm_hobj_new
    imul rcx, rax, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_EVENT
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    jmp .handled

.dm_bytag:
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 16], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call dom_tag_from_name
    mov r14d, eax
    mov r8, [rbx + VM_DOC]
    mov r15d, [r8 + DOC_NODE_COUNT]
    xor ecx, ecx
.dbt_l:
    cmp ecx, r15d
    jae .handled
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    mov rax, rcx
    shl rax, 7
    cmp dword [r9 + rax + NODE_TYPE], NODE_ELEMENT
    jne .dbt_n
    cmp [r9 + rax + NODE_TAG_ID], r14d
    jne .dbt_n
    push rcx
    sub rsp, 32
    mov dword [rsp + VAL_TYPE], JVT_NODE
    mov [rsp + VAL_DATA], rcx
    mov rdi, rbx
    mov esi, [rsp + 32 + 8 + 16]
    mov rdx, rsp
    call vm_harr_push
    add rsp, 32
    pop rcx
.dbt_n:
    inc ecx
    jmp .dbt_l

.dm_bycls:
    ; Delegate via querySelectorAll(".cls")
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 16], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov byte [r12 + PF_SCRATCH], '.'
    mov rdx, [rsp + 8]
    cmp rdx, 250
    jbe .dbc_l
    mov rdx, 250
.dbc_l:
    lea rdi, [r12 + PF_SCRATCH + 1]
    mov rsi, [rsp]
    push rdx
    call mem_copy
    pop rdx
    inc rdx
    mov rdi, [rbx + VM_DOC]
    lea rsi, [r12 + PF_SCRATCH]
    lea rcx, [r12 + PF_SCRATCH + 256]
    mov r8d, 180
    call dom_query_selector_all
    mov r14, rax
    xor ecx, ecx
.dbc_p:
    cmp rcx, r14
    jae .handled
    push rcx
    mov eax, [r12 + PF_SCRATCH + 256 + rcx*4]
    sub rsp, 32
    mov dword [rsp + VAL_TYPE], JVT_NODE
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp + 32 + 8 + 16]
    mov rdx, rsp
    call vm_harr_push
    add rsp, 32
    pop rcx
    inc rcx
    jmp .dbc_p

.dm_remlst:
    mov rdi, rbx
    mov esi, -1                 ; document
    mov rdx, r12
    call es_remove_ev_listener
    jmp .handled

.dm_disp:
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    mov esi, -1
    lea rdx, [r12 + PF_ARGS]
    call es_dispatch_event
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax

.handled:
    mov eax, 1
    jmp .ret
.miss:
    xor eax, eax
.ret:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; es_dom_get_prop(rdi=vm, esi=node_idx, rdx=name_ptr, rcx=name_len, r8=out_val) -> eax=1/0
; Handles ALL standard DOM node properties + expando property fallback!
; ============================================================================
es_dom_get_prop:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    mov r12d, esi               ; node_idx
    mov r13, rdx                ; name_ptr
    mov r14, rcx                ; name_len
    mov r15, r8                 ; out_val

    mov r8, [rbx + VM_DOC]
    cmp r12d, [r8 + DOC_NODE_COUNT]
    jae .miss
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r12d
    shl rax, 7
    lea r8, [r9 + rax]          ; DomNode*
    mov [rsp], r8

    ; dataset -> OBJ_DATASET
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_dataset]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .g_el_hidden
    mov dword [r15 + VAL_TYPE], JVT_OBJ
    mov [r15 + VAL_EXTRA], r12d
    mov qword [r15 + VAL_DATA], OBJ_DATASET
    jmp .hit

.g_el_hidden:
    ; HTMLElement.hidden boolean getter (only when no custom prototype accessor overrides it!)
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_doc_hidden]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .g_sr_props
    mov r8, [rsp]
    cmp dword [r8 + NODE_TYPE], NODE_ELEMENT
    jne .g_sr_props
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_doc_hidden]
    mov ecx, 6
    call vm_node_has_accessor
    test eax, eax
    jnz .miss                   ; let Custom Element prototype getter handle it!
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    lea rdx, [rel s_doc_hidden]
    mov ecx, 6
    xor r8d, r8d
    xor r9d, r9d
    call dom_get_attr
    mov dword [r15 + VAL_TYPE], JVT_BOOL
    mov [r15 + VAL_DATA], rax
    jmp .hit

.g_sr_props:
    ; ShadowRoot properties: shadowRoot.host & shadowRoot.mode
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    call dom_get_shadow_host
    test eax, eax
    js .g_src_attr
    mov [rsp + 8], eax          ; host_idx
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_host]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .g_sr_mode
    mov eax, [rsp + 8]
    mov dword [r15 + VAL_TYPE], JVT_NODE
    mov [r15 + VAL_DATA], rax
    jmp .hit
.g_sr_mode:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel sv10_mode]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .g_nt
    mov r8, [rsp]
    test dword [r8 + NODE_FLAGS], 0x100
    jnz .g_sr_closed
    lea rax, [rel s_open]
    mov ecx, 4
    jmp .g_sr_mret
.g_sr_closed:
    lea rax, [rel s_closed]
    mov ecx, 6
.g_sr_mret:
    mov dword [r15 + VAL_TYPE], JVT_STR
    mov [r15 + VAL_DATA], rax
    mov [r15 + VAL_LEN], rcx
    jmp .hit

.g_src_attr:
    ; el.src getter (only on media/resource elements, never shadow custom elements!)
    mov r8, [rsp]
    mov eax, [r8 + NODE_TAG_ID]
    cmp eax, TAG_IMG
    je .g_src_chk
    cmp eax, TAG_SCRIPT
    je .g_src_chk
    cmp eax, TAG_VIDEO
    je .g_src_chk
    cmp eax, TAG_AUDIO
    jne .g_nt
.g_src_chk:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel sv10_src]
    mov ecx, 3
    call str_eq
    test eax, eax
    jz .g_nt
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    lea rdx, [rel sv10_src]
    mov ecx, 3
    lea r8, [rsp + 16]
    lea r9, [rsp + 24]
    call dom_get_attr
    test eax, eax
    jz .g_nt
    mov dword [r15 + VAL_TYPE], JVT_STR
    mov rax, [rsp + 16]
    mov [r15 + VAL_DATA], rax
    mov rax, [rsp + 24]
    mov [r15 + VAL_LEN], rax
    jmp .hit

.g_nt:
    ; HTMLImageElement properties on <img>: complete, naturalWidth, naturalHeight
    mov r8, [rsp]
    cmp dword [r8 + NODE_TAG_ID], TAG_IMG
    jne .g_nt_media
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_complete_k]
    mov ecx, 8
    call str_eq
    test eax, eax
    jnz .g_img_comp
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_natWidth_k]
    mov ecx, 12
    call str_eq
    test eax, eax
    jnz .g_img_nw
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_natHeight_k]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .g_nt_real
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    lea rdx, [rel sv10_src]
    mov ecx, 3
    lea r8, [rsp + 16]
    lea r9, [rsp + 24]
    call dom_get_attr
    xor ecx, ecx
    test eax, eax
    jz .g_img_dim_ret
    cmp qword [rsp + 24], 0
    je .g_img_dim_ret
    mov ecx, 270
    jmp .g_img_dim_ret
.g_img_nw:
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    lea rdx, [rel sv10_src]
    mov ecx, 3
    lea r8, [rsp + 16]
    lea r9, [rsp + 24]
    call dom_get_attr
    xor ecx, ecx
    test eax, eax
    jz .g_img_dim_ret
    cmp qword [rsp + 24], 0
    je .g_img_dim_ret
    mov ecx, 480
.g_img_dim_ret:
    mov dword [r15 + VAL_TYPE], JVT_INT
    mov [r15 + VAL_DATA], rcx
    jmp .hit
.g_img_comp:
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    lea rdx, [rel sv10_src]
    mov ecx, 3
    lea r8, [rsp + 16]
    lea r9, [rsp + 24]
    call dom_get_attr
    xor ecx, ecx
    test eax, eax
    jz .g_img_c_ret
    cmp qword [rsp + 24], 0
    je .g_img_c_ret
    mov ecx, 1
.g_img_c_ret:
    mov dword [r15 + VAL_TYPE], JVT_BOOL
    mov [r15 + VAL_DATA], rcx
    jmp .hit

.g_nt_media:
    ; HTMLMediaElement properties on <video> / <audio>
    mov r8, [rsp]
    mov eax, [r8 + NODE_TAG_ID]
    cmp eax, TAG_VIDEO
    je .g_media
    cmp eax, TAG_AUDIO
    jne .g_nt_real
.g_media:
    sub rsp, 64
    mov edi, [r8 + NODE_IMG_INDEX]
    cmp edi, 4
    jb .gm_sl
    xor edi, edi
.gm_sl:
    mov rsi, rsp
    call mp4_video_get_state
    test eax, eax
    jz .gm_chk
    ; Inactive slot -> zero state (paused=true)
    mov rdi, rsp
    mov esi, 64
    call mem_zero
.gm_chk:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_currentTime_k]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .gm_dur
    mov eax, [rsp + 12]
    cvtsi2sd xmm0, rax
    divsd xmm0, [rel es_f64_1000]
    mov dword [r15 + VAL_TYPE], JVT_FLOAT
    movsd [r15 + VAL_DATA], xmm0
    add rsp, 64
    jmp .hit
.gm_dur:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_duration_k]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .gm_paused
    mov eax, [rsp + 16]
    cvtsi2sd xmm0, rax
    divsd xmm0, [rel es_f64_1000]
    mov dword [r15 + VAL_TYPE], JVT_FLOAT
    movsd [r15 + VAL_DATA], xmm0
    add rsp, 64
    jmp .hit
.gm_paused:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_paused_k]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .gm_muted
    xor eax, eax
    cmp dword [rsp + 0], 0
    sete al
    mov dword [r15 + VAL_TYPE], JVT_BOOL
    mov [r15 + VAL_DATA], rax
    add rsp, 64
    jmp .hit
.gm_muted:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_muted_k]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .gm_ended
    xor eax, eax
    cmp dword [rsp + 4], 0
    setne al
    mov dword [r15 + VAL_TYPE], JVT_BOOL
    mov [r15 + VAL_DATA], rax
    add rsp, 64
    jmp .hit
.gm_ended:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_ended_k]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .gm_vw
    xor eax, eax
    cmp dword [rsp + 8], 0
    setne al
    mov dword [r15 + VAL_TYPE], JVT_BOOL
    mov [r15 + VAL_DATA], rax
    add rsp, 64
    jmp .hit
.gm_vw:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_videoWidth_k]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .gm_vh
    mov eax, [rsp + 20]
    mov dword [r15 + VAL_TYPE], JVT_INT
    mov [r15 + VAL_DATA], rax
    add rsp, 64
    jmp .hit
.gm_vh:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_videoHeight_k]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .gm_done
    mov eax, [rsp + 24]
    mov dword [r15 + VAL_TYPE], JVT_INT
    mov [r15 + VAL_DATA], rax
    add rsp, 64
    jmp .hit
.gm_done:
    add rsp, 64
.g_nt_real:
    ; nodeType (W3C: 1=ELEMENT, 3=TEXT, 8=COMMENT, 9=DOCUMENT, 11=FRAGMENT)
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_nodeType]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .g_nn
    mov r8, [rsp]
    mov eax, [r8 + NODE_TYPE]
    cmp eax, NODE_ELEMENT
    je .nt_1
    cmp eax, NODE_TEXT
    je .nt_3
    cmp eax, NODE_COMMENT
    je .nt_8
    cmp eax, NODE_DOCUMENT
    je .nt_9
    cmp eax, NODE_FRAGMENT
    je .nt_11
    mov eax, 1
    jmp .nt_s
.nt_1:  mov eax, 1
        jmp .nt_s
.nt_3:  mov eax, 3
        jmp .nt_s
.nt_8:  mov eax, 8
        jmp .nt_s
.nt_9:  mov eax, 9
        jmp .nt_s
.nt_11: mov eax, 11
.nt_s:
    mov dword [r15 + VAL_TYPE], JVT_INT
    mov [r15 + VAL_DATA], rax
    jmp .hit

.g_nn:
    ; nodeName / tagName (UPPERCASE for elements!) / localName (lowercase)
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_nodeName]
    mov ecx, 8
    call str_eq
    test eax, eax
    jnz .do_upper_tag
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_tagName]
    mov ecx, 7
    call str_eq
    test eax, eax
    jnz .do_upper_tag
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_localName]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .g_parent
    ; localName (lowercase) — preserve custom-element tag names stored on TAG_UNKNOWN!
    mov r8, [rsp]
    mov edi, [r8 + NODE_TAG_ID]
    cmp edi, TAG_UNKNOWN
    jne .ln_known
    mov rax, [r8 + NODE_TEXT_PTR]
    test rax, rax
    jz .ln_known
    mov ecx, [r8 + NODE_TEXT_LEN]
    test ecx, ecx
    jle .ln_known
    mov dword [r15 + VAL_TYPE], JVT_STR
    mov [r15 + VAL_DATA], rax
    mov [r15 + VAL_LEN], rcx
    jmp .hit
.ln_known:
    call dom_tag_name
    mov rdi, rax
    push rax
    call str_len
    pop r8
    mov dword [r15 + VAL_TYPE], JVT_STR
    mov [r15 + VAL_DATA], r8
    mov [r15 + VAL_LEN], rax
    jmp .hit

.do_upper_tag:
    mov r8, [rsp]
    mov eax, [r8 + NODE_TYPE]
    cmp eax, NODE_TEXT
    je .tn_text
    cmp eax, NODE_COMMENT
    je .tn_cmt
    cmp eax, NODE_DOCUMENT
    je .tn_doc
    cmp eax, NODE_FRAGMENT
    je .tn_frag
    mov edi, [r8 + NODE_TAG_ID]
    cmp edi, TAG_UNKNOWN
    jne .ut_known
    mov r12, [r8 + NODE_TEXT_PTR]
    test r12, r12
    jz .ut_known
    mov r13d, [r8 + NODE_TEXT_LEN]
    test r13d, r13d
    jg .ut_dup
.ut_known:
    call dom_tag_name
    mov r12, rax
    mov rdi, rax
    call str_len
    mov r13, rax
.ut_dup:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call vm_arena_strdup
    xor ecx, ecx
.up_tl:
    cmp rcx, r13
    jae .up_td
    mov dl, [rax + rcx]
    cmp dl, 'a'
    jb .up_tn
    cmp dl, 'z'
    ja .up_tn
    sub dl, 32
    mov [rax + rcx], dl
.up_tn:
    inc rcx
    jmp .up_tl
.up_td:
    mov dword [r15 + VAL_TYPE], JVT_STR
    mov [r15 + VAL_DATA], rax
    mov [r15 + VAL_LEN], r13
    jmp .hit
.tn_text: lea rax, [rel s_hash_text]
          mov ecx, 5
          jmp .tn_st
.tn_cmt:  lea rax, [rel s_hash_comment]
          mov ecx, 8
          jmp .tn_st
.tn_doc:  lea rax, [rel s_hash_doc]
          mov ecx, 9
          jmp .tn_st
.tn_frag: lea rax, [rel s_hash_frag]
          mov ecx, 18
.tn_st:
    mov dword [r15 + VAL_TYPE], JVT_STR
    mov [r15 + VAL_DATA], rax
    mov [r15 + VAL_LEN], rcx
    jmp .hit

.g_parent:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_parentNode]
    mov ecx, 10
    call str_eq
    test eax, eax
    jnz .do_parent
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_parentElement]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .g_first
.do_parent:
    mov r8, [rsp]
    mov eax, [r8 + NODE_PARENT]
    test eax, eax
    js .ret_js_null
    mov dword [r15 + VAL_TYPE], JVT_NODE
    mov [r15 + VAL_DATA], rax
    jmp .hit

.g_first:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_firstChild]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .g_last
    mov r8, [rsp]
    mov eax, [r8 + NODE_FIRST_CHILD]
    test eax, eax
    js .ret_js_null
    mov dword [r15 + VAL_TYPE], JVT_NODE
    mov [r15 + VAL_DATA], rax
    jmp .hit

.g_last:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_lastChild]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .g_next
    mov r8, [rsp]
    mov eax, [r8 + NODE_LAST_CHILD]
    test eax, eax
    js .ret_js_null
    mov dword [r15 + VAL_TYPE], JVT_NODE
    mov [r15 + VAL_DATA], rax
    jmp .hit

.g_next:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_nextSibling]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .g_prev
    mov r8, [rsp]
    mov eax, [r8 + NODE_NEXT_SIBLING]
    test eax, eax
    js .ret_js_null
    mov dword [r15 + VAL_TYPE], JVT_NODE
    mov [r15 + VAL_DATA], rax
    jmp .hit

.g_prev:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_prevSibling]
    mov ecx, 15
    call str_eq
    test eax, eax
    jz .g_cns
    mov r8, [rsp]
    mov eax, [r8 + NODE_PARENT]
    test eax, eax
    js .ret_js_null
    mov r9, [rbx + VM_DOC]
    mov r10, [r9 + DOC_NODES_PTR]
    shl rax, 7
    mov ecx, [r10 + rax + NODE_FIRST_CHILD]
    mov edx, -1
.gp_l:
    test ecx, ecx
    js .ret_js_null
    cmp ecx, r12d
    je .gp_f
    mov edx, ecx
    movsxd rax, ecx
    shl rax, 7
    mov ecx, [r10 + rax + NODE_NEXT_SIBLING]
    jmp .gp_l
.gp_f:
    test edx, edx
    js .ret_js_null
    mov dword [r15 + VAL_TYPE], JVT_NODE
    mov [r15 + VAL_DATA], rdx
    jmp .hit

.g_cns:
    ; childNodes (all children) / children (elements only)
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_childNodes]
    mov ecx, 10
    call str_eq
    test eax, eax
    jnz .do_cns_all
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_children]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .g_nval
    mov dword [rsp + 8], 1      ; elements only
    jmp .do_cns
.do_cns_all:
    mov dword [rsp + 8], 0
.do_cns:
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 12], eax
    mov dword [r15 + VAL_TYPE], JVT_ARR
    mov [r15 + VAL_DATA], rax
    mov r8, [rsp]
    mov ecx, [r8 + NODE_FIRST_CHILD]
.cn_l:
    test ecx, ecx
    js .hit
    mov r9, [rbx + VM_DOC]
    mov r10, [r9 + DOC_NODES_PTR]
    movsxd rax, ecx
    shl rax, 7
    mov edx, [r10 + rax + NODE_NEXT_SIBLING]
    cmp dword [rsp + 8], 0
    je .cn_push
    cmp dword [r10 + rax + NODE_TYPE], NODE_ELEMENT
    jne .cn_next
.cn_push:
    push rdx
    sub rsp, 32
    mov dword [rsp + VAL_TYPE], JVT_NODE
    mov [rsp + VAL_DATA], rcx
    mov rdi, rbx
    mov esi, [rsp + 32 + 8 + 12]
    mov rdx, rsp
    call vm_harr_push
    add rsp, 32
    pop rdx
.cn_next:
    mov ecx, edx
    jmp .cn_l

.g_nval:
    ; firstElementChild / lastElementChild / nextElementSibling / previousElementSibling
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_firstElChild]
    mov ecx, 17
    call str_eq
    test eax, eax
    jz .g_lec
    mov r8, [rsp]
    mov ecx, [r8 + NODE_FIRST_CHILD]
    mov r9, [rbx + VM_DOC]
    mov r10, [r9 + DOC_NODES_PTR]
.fec_l:
    test ecx, ecx
    js .el_null
    cmp ecx, [r9 + DOC_NODE_COUNT]
    jae .el_null
    movsxd rax, ecx
    shl rax, 7
    cmp dword [r10 + rax + NODE_TYPE], NODE_ELEMENT
    je .el_ret
    mov ecx, [r10 + rax + NODE_NEXT_SIBLING]
    jmp .fec_l
.g_lec:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_lastElChild]
    mov ecx, 16
    call str_eq
    test eax, eax
    jz .g_nes
    mov r8, [rsp]
    mov ecx, [r8 + NODE_FIRST_CHILD]
    mov edx, -1
    mov r9, [rbx + VM_DOC]
    mov r10, [r9 + DOC_NODES_PTR]
.lec_l:
    test ecx, ecx
    js .lec_d
    cmp ecx, [r9 + DOC_NODE_COUNT]
    jae .lec_d
    movsxd rax, ecx
    shl rax, 7
    cmp dword [r10 + rax + NODE_TYPE], NODE_ELEMENT
    jne .lec_n
    mov edx, ecx
.lec_n:
    mov ecx, [r10 + rax + NODE_NEXT_SIBLING]
    jmp .lec_l
.lec_d:
    mov ecx, edx
    test ecx, ecx
    js .el_null
    jmp .el_ret
.g_nes:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_nextElSib]
    mov ecx, 18
    call str_eq
    test eax, eax
    jz .g_pes
    mov r8, [rsp]
    mov ecx, [r8 + NODE_NEXT_SIBLING]
    mov r9, [rbx + VM_DOC]
    mov r10, [r9 + DOC_NODES_PTR]
.nes_l:
    test ecx, ecx
    js .el_null
    cmp ecx, [r9 + DOC_NODE_COUNT]
    jae .el_null
    movsxd rax, ecx
    shl rax, 7
    cmp dword [r10 + rax + NODE_TYPE], NODE_ELEMENT
    je .el_ret
    mov ecx, [r10 + rax + NODE_NEXT_SIBLING]
    jmp .nes_l
.g_pes:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_prevElSib]
    mov ecx, 22
    call str_eq
    test eax, eax
    jz .g_nval_real
    mov r8, [rsp]
    mov ecx, [r8 + NODE_PARENT]
    test ecx, ecx
    js .el_null
    mov r9, [rbx + VM_DOC]
    cmp ecx, [r9 + DOC_NODE_COUNT]
    jae .el_null
    mov r10, [r9 + DOC_NODES_PTR]
    movsxd rax, ecx
    shl rax, 7
    mov ecx, [r10 + rax + NODE_FIRST_CHILD]
    mov edx, -1
.pes_l:
    test ecx, ecx
    js .el_null
    cmp ecx, r12d
    je .pes_hit
    cmp ecx, [r9 + DOC_NODE_COUNT]
    jae .el_null
    movsxd rax, ecx
    shl rax, 7
    cmp dword [r10 + rax + NODE_TYPE], NODE_ELEMENT
    jne .pes_n
    mov edx, ecx
.pes_n:
    mov ecx, [r10 + rax + NODE_NEXT_SIBLING]
    jmp .pes_l
.pes_hit:
    mov ecx, edx
    test ecx, ecx
    js .el_null
.el_ret:
    mov dword [r15 + VAL_TYPE], JVT_NODE
    mov [r15 + VAL_DATA], rcx
    mov qword [r15 + VAL_LEN], 0
    jmp .hit
.el_null:
    mov rdi, r15
    call val_set_js_null
    jmp .hit

.g_nval_real:
    ; nodeValue (all nodes: null on Element, text on Text/Comment)
    ; data (ONLY on CharacterData: Text & Comment! On Elements, fall through to expando/prototype!)
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_nodeValue]
    mov ecx, 9
    call str_eq
    test eax, eax
    jnz .do_nval
    mov r8, [rsp]
    mov eax, [r8 + NODE_TYPE]
    cmp eax, NODE_TEXT
    je .chk_cd_data
    cmp eax, NODE_COMMENT
    jne .g_outer
.chk_cd_data:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_data]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .g_outer
.do_nval:
    mov r8, [rsp]
    mov eax, [r8 + NODE_TYPE]
    cmp eax, NODE_TEXT
    je .nv_tx
    cmp eax, NODE_COMMENT
    jne .ret_js_null
.nv_tx:
    mov rax, [r8 + NODE_TEXT_PTR]
    test rax, rax
    jnz .nv_ok
    lea rax, [rel s_empty]
.nv_ok:
    mov dword [r15 + VAL_TYPE], JVT_STR
    mov [r15 + VAL_DATA], rax
    mov eax, [r8 + NODE_TEXT_LEN]
    mov [r15 + VAL_LEN], rax
    jmp .hit

.g_outer:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_outerHTML]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .g_nsuri
    sub rsp, 1024
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    mov rdx, rsp
    mov ecx, 1020
    call dom_get_outer_html
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, rax
    push rax
    call vm_arena_strdup
    pop rcx
    add rsp, 1024
    mov dword [r15 + VAL_TYPE], JVT_STR
    mov [r15 + VAL_DATA], rax
    mov [r15 + VAL_LEN], rcx
    jmp .hit

.g_nsuri:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_namespaceURI]
    mov ecx, 12
    call str_eq
    test eax, eax
    jz .g_owndoc
    mov dword [r15 + VAL_TYPE], JVT_STR
    lea rax, [rel s_xhtml_ns]
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 28
    jmp .hit

.g_owndoc:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_ownerDocument]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .g_content
    mov dword [r15 + VAL_TYPE], JVT_OBJ
    mov qword [r15 + VAL_DATA], OBJ_DOCUMENT
    jmp .hit

.g_content:
    ; <template>.content -> cached NODE_FRAGMENT; parsedDoc.body -> self if NODE_FRAGMENT
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_content]
    mov ecx, 7
    call str_eq
    test eax, eax
    jnz .gc_content
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_body]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .g_attrs
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r12d
    shl rax, 7
    cmp dword [r9 + rax + NODE_TYPE], NODE_FRAGMENT
    jne .g_attrs
.gc_self:
    mov dword [r15 + VAL_TYPE], JVT_NODE
    mov [r15 + VAL_DATA], r12
    jmp .hit
.gc_content:
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r12d
    shl rax, 7
    cmp dword [r9 + rax + NODE_TYPE], NODE_FRAGMENT
    je .gc_self
    cmp dword [r9 + rax + NODE_TAG_ID], TAG_TEMPLATE
    jne .g_attrs
    mov rdi, rbx
    mov esi, r12d
    call es_template_get_frag
    test eax, eax
    js .g_attrs
    mov dword [r15 + VAL_TYPE], JVT_NODE
    mov [r15 + VAL_DATA], rax
    jmp .hit

.g_attrs:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_isConnected]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .g_attrs2
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    mov edx, r12d
    xor eax, eax
.gic_l:
    test edx, edx
    jz .gic_yes
    js .gic_set
    cmp edx, [r8 + DOC_NODE_COUNT]
    jae .gic_set
    movsxd rcx, edx
    shl rcx, 7
    mov eax, [r9 + rcx + NODE_PARENT]
    test eax, eax
    jns .gic_next
    ; If node is a ShadowRoot, cross shadow boundary to its host element!
    push r8
    push r9
    mov rdi, r8
    mov esi, edx
    call dom_get_shadow_host
    pop r9
    pop r8
    test eax, eax
    js .gic_no
.gic_next:
    mov edx, eax
    xor eax, eax
    jmp .gic_l
.gic_no:
    xor eax, eax
    jmp .gic_set
.gic_yes:
    mov eax, 1
.gic_set:
    mov dword [r15 + VAL_TYPE], JVT_BOOL
    mov [r15 + VAL_DATA], rax
    jmp .hit
.g_attrs2:
    ; Standard DOM layout geometry metrics (pre-layout viewport defaults so responsive components mount cleanly)
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_clientWidth]
    mov ecx, 11
    call str_eq
    test eax, eax
    jnz .g_geom_w
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_offsetWidth]
    mov ecx, 11
    call str_eq
    test eax, eax
    jnz .g_geom_w
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_scrollWidth]
    mov ecx, 11
    call str_eq
    test eax, eax
    jnz .g_geom_w
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_clientHeight]
    mov ecx, 12
    call str_eq
    test eax, eax
    jnz .g_geom_h
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_offsetHeight]
    mov ecx, 12
    call str_eq
    test eax, eax
    jnz .g_geom_h
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_scrollHeight]
    mov ecx, 12
    call str_eq
    test eax, eax
    jnz .g_geom_h
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_offsetTop]
    mov ecx, 9
    call str_eq
    test eax, eax
    jnz .g_geom_0
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_offsetLeft]
    mov ecx, 10
    call str_eq
    test eax, eax
    jnz .g_geom_0
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_scrollTop]
    mov ecx, 9
    call str_eq
    test eax, eax
    jnz .g_geom_0
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_scrollLeft]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .g_attrs_real
.g_geom_0:
    mov dword [r15 + VAL_TYPE], JVT_INT
    mov qword [r15 + VAL_DATA], 0
    jmp .hit
.g_geom_w:
    mov dword [r15 + VAL_TYPE], JVT_INT
    mov qword [r15 + VAL_DATA], 1280
    jmp .hit
.g_geom_h:
    mov dword [r15 + VAL_TYPE], JVT_INT
    mov qword [r15 + VAL_DATA], 800
    jmp .hit
.g_attrs_real:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_attributes]
    mov ecx, 10
    call str_eq
    test eax, eax
    jz .g_expando
    ; Build Array of {name, value} HOBJs for all attributes on node r12d
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 0], eax          ; arr_id
    mov dword [r15 + VAL_TYPE], JVT_ARR
    mov [r15 + VAL_DATA], rax
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r12d
    shl rax, 7
    mov eax, [r9 + rax + NODE_FIRST_ATTR]
.ga_l:
    test eax, eax
    js .hit
    mov [rsp + 4], eax          ; cur attr idx
    mov rdi, rbx
    call vm_hobj_new
    mov [rsp + 8], eax          ; attr hobj
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_ATTRS_PTR]
    movsxd rcx, dword [rsp + 4]
    shl rcx, 5                  ; * ATTR_SIZE (32)
    mov eax, [r9 + rcx + ATTR_NEXT]
    mov [rsp + 12], eax         ; next attr idx
    sub rsp, 32
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov rax, [r9 + rcx + ATTR_NAME_PTR]
    mov [rsp + VAL_DATA], rax
    mov eax, [r9 + rcx + ATTR_NAME_LEN]
    mov [rsp + VAL_LEN], rax
    push r9
    push rcx
    mov rdi, rbx
    mov esi, [rsp + 48 + 8]
    lea rdx, [rel s_name]
    mov ecx, 4
    lea r8, [rsp + 16]
    call vm_hobj_set
    pop rcx
    pop r9
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov rax, [r9 + rcx + ATTR_VAL_PTR]
    mov [rsp + VAL_DATA], rax
    mov eax, [r9 + rcx + ATTR_VAL_LEN]
    mov [rsp + VAL_LEN], rax
    mov rdi, rbx
    mov esi, [rsp + 32 + 8]
    lea rdx, [rel s_value]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 32 + 8]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 32 + 0]
    mov rdx, rsp
    call vm_harr_push
    add rsp, 32
    mov eax, [rsp + 12]
    jmp .ga_l

.g_expando:
    ; Check node's expando HOBJ (CRITICAL for Preact __k/_listeners, React __reactFiber$, htmx!)
    mov rdi, rbx
    mov esi, r12d
    call vm_get_node_expando
    test eax, eax
    js .g_on_chk
    mov rdi, rbx
    mov esi, eax
    mov rdx, r13
    mov rcx, r14
    mov r8, r15
    call vm_hobj_get
    test eax, eax
    jnz .hit
.g_on_chk:
    ; Standard DOM on* event handler properties are always lowercase (e.g. onclick, oninput),
    ; NEVER camelCase (e.g. onIronResize, onExpandClick), so `"onclick" in el` is true for Preact!
    cmp r14, 4
    jb .g_dom_mchk
    cmp word [r13], "on"
    jne .g_dom_mchk
    cmp byte [r13 + 2], 'a'
    jb .g_dom_mchk
    cmp byte [r13 + 2], 'z'
    ja .g_dom_mchk
    mov rdi, r15
    call val_set_js_null
    jmp .hit
.g_dom_mchk:
    ; Feature detection for DOM methods as properties (CRITICAL for htmx: `!!e.hasAttribute`, `if(e.querySelectorAll)`, `if(e.closest)`)
    %macro CHK_DM_PROP 3
        mov rdi, r13
        mov rsi, r14
        lea rdx, [rel %1]
        mov ecx, %2
        call str_eq
        test eax, eax
        jz %%n
        mov eax, %3
        jmp .g_ret_dmfn
    %%n:
    %endmacro
    CHK_DM_PROP s_hasAttribute, 12, NFN_DOM_HAS_ATTR
    CHK_DM_PROP s_hasAttributes, 13, NFN_DOM_HAS_ATTRS
    CHK_DM_PROP s_getAttribute, 12, NFN_DOM_GET_ATTR
    CHK_DM_PROP s_setAttribute, 12, NFN_DOM_SET_ATTR
    CHK_DM_PROP s_removeAttribute, 15, NFN_DOM_REM_ATTR
    CHK_DM_PROP s_querySelectorAll, 16, NFN_DOM_QSA
    CHK_DM_PROP s_querySelector, 13, NFN_DOM_QS
    CHK_DM_PROP s_closest, 7, NFN_DOM_CLOSEST
    CHK_DM_PROP s_matches, 7, NFN_DOM_MATCHES
    CHK_DM_PROP s_addEventListener, 16, NFN_DOM_ADD_EV
    CHK_DM_PROP s_removeEvLst, 19, NFN_DOM_REM_EV
    CHK_DM_PROP s_dispatchEvent, 13, NFN_DOM_DISP_EV
    CHK_DM_PROP s_appendChild, 11, NFN_DOM_APPEND
    CHK_DM_PROP s_removeChild, 11, NFN_DOM_REMOVE_CH
    CHK_DM_PROP s_insertBefore, 12, NFN_DOM_INSERT_BEF
    CHK_DM_PROP s_replaceChild, 12, NFN_DOM_REPLACE_CH
    CHK_DM_PROP s_cloneNode, 9, NFN_DOM_CLONE
    CHK_DM_PROP s_contains, 8, NFN_DOM_CONTAINS
    CHK_DM_PROP s_canPlayType_k, 11, NFN_DOM_CANPLAY
    CHK_DM_PROP s_getRootNode, 11, NFN_DOM_GET_ROOT
    CHK_DM_PROP s_getBCR, 21, NFN_DOM_GBCR
    CHK_DM_PROP s_remove, 6, NFN_DOM_REMOVE
    CHK_DM_PROP s_attachShadow_es, 12, NFN_DOM_ATTACH_SH
    CHK_DM_PROP s_click, 5, NFN_IDB_NOOP
    jmp .miss
.g_ret_dmfn:
    mov dword [r15 + VAL_TYPE], JVT_NATIVE_FN
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0
    jmp .hit

.ret_js_null:
    mov rdi, r15
    call val_set_js_null
.hit:
    mov eax, 1
    jmp .ret
.miss:
    xor eax, eax
.ret:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; es_dom_set_prop(rdi=vm, esi=node_idx, rdx=name_ptr, rcx=name_len, r8=val_ptr) -> eax=1/0
; Handles nodeValue/data (CRITICAL for React & Preact text updates!), innerText,
; checked/disabled/type, and falls back to node expando HOBJ for ANY custom prop!
; ============================================================================
es_dom_set_prop:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov r14, rcx
    mov r15, r8

    ; nodeValue (Text/Comment only) / data (Text/Comment only — NEVER overwrite Element.data or TAG_UNKNOWN name!)
    mov r8, [rbx + VM_DOC]
    cmp r12d, [r8 + DOC_NODE_COUNT]
    jae .chk_it
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r12d
    shl rax, 7
    mov eax, [r9 + rax + NODE_TYPE]
    cmp eax, NODE_TEXT
    je .chk_cd_set
    cmp eax, NODE_COMMENT
    jne .chk_it
.chk_cd_set:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_nodeValue]
    mov ecx, 9
    call str_eq
    test eax, eax
    jnz .set_nval
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_data]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .chk_it
.set_nval:
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov r8, [rbx + VM_DOC]
    lea rdi, [r8 + DOC_ARENA]
    mov rsi, [rsp]
    mov rdx, [rsp + 8]
    call arena_strdup
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    mov [r9 + rcx + NODE_TEXT_PTR], rax
    mov eax, [rsp + 8]
    mov [r9 + rcx + NODE_TEXT_LEN], eax
    mov dword [r8 + DOC_DIRTY], 1
    jmp .hit

.chk_it:
    ; HTMLElement.hidden = bool -> reflect to HTML hidden attribute (unless Custom Element defines accessor!)
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_doc_hidden]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .chk_it_real
    mov r8, [rbx + VM_DOC]
    cmp r12d, [r8 + DOC_NODE_COUNT]
    jae .chk_it_real
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r12d
    shl rax, 7
    cmp dword [r9 + rax + NODE_TYPE], NODE_ELEMENT
    jne .chk_it_real
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_doc_hidden]
    mov ecx, 6
    call vm_node_has_accessor
    test eax, eax
    jnz .set_expando_real       ; invoke Custom Element prototype setter!
    mov rdi, r15
    call val_is_truthy
    test eax, eax
    jz .hid_rem
    ; Set hidden="" attribute
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    lea rdx, [rel s_doc_hidden]
    mov ecx, 6
    lea r8, [rel s_doc_hidden + 6]
    xor r9d, r9d
    call dom_set_attr
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    jmp .hit
.hid_rem:
    ; Remove hidden attribute from node's attr chain
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    mov r10, [r8 + DOC_ATTRS_PTR]
    movsxd rax, r12d
    shl rax, 7
    lea r11, [r9 + rax + NODE_FIRST_ATTR]
.hid_rl:
    mov ecx, [r11]
    test ecx, ecx
    js .hit
    movsxd rdx, ecx
    shl rdx, 5
    push r10
    push r11
    push rdx
    mov rdi, [r10 + rdx + ATTR_NAME_PTR]
    mov esi, [r10 + rdx + ATTR_NAME_LEN]
    lea rdx, [rel s_doc_hidden]
    mov ecx, 6
    call str_eq_ci
    pop rdx
    pop r11
    pop r10
    test eax, eax
    jnz .hid_un
    lea r11, [r10 + rdx + ATTR_NEXT]
    jmp .hid_rl
.hid_un:
    mov eax, [r10 + rdx + ATTR_NEXT]
    mov [r11], eax
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    jmp .hit

.chk_it_real:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_innerText]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .chk_src_set
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    call dom_set_text_content
    jmp .hit

.chk_src_set:
    ; el.src = url -> only on resource/media tags (never shadow custom elements' .src property!)
    mov r8, [rbx + VM_DOC]
    cmp r12d, [r8 + DOC_NODE_COUNT]
    jae .set_expando
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r12d
    shl rax, 7
    mov eax, [r9 + rax + NODE_TAG_ID]
    cmp eax, TAG_IMG
    je .chk_src_go
    cmp eax, TAG_SCRIPT
    je .chk_src_go
    cmp eax, TAG_VIDEO
    je .chk_src_go
    cmp eax, TAG_AUDIO
    jne .set_expando
.chk_src_go:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel sv10_src]
    mov ecx, 3
    call str_eq
    test eax, eax
    jnz .do_src_attr
    ; Reflect img/video.width and .height to HTML attributes!
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_width]
    mov ecx, 5
    call str_eq
    test eax, eax
    jnz .do_wh_attr
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_height]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .set_expando
.do_wh_attr:
    ; Only reflect positive numeric width/height (ignore undefined/null/0)
    cmp dword [r15 + VAL_TYPE], JVT_NULL
    je .hit
    mov rdi, r15
    call val_to_int
    cmp rax, 1
    jl .hit
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    mov rdx, r13
    mov rcx, r14
    mov r8, [rsp]
    mov r9, [rsp + 8]
    call dom_set_attr
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    jmp .hit
.do_src_attr:
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    lea rdx, [rel sv10_src]
    mov ecx, 3
    mov r8, [rsp]
    mov r9, [rsp + 8]
    call dom_set_attr
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    mov rdi, rbx
    mov esi, r12d
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    call es_mse_on_video_src
    jmp .hit

.set_expando:
    ; HTMLMediaElement setters on <video> / <audio>: currentTime, muted
    mov r8, [rbx + VM_DOC]
    cmp r12d, [r8 + DOC_NODE_COUNT]
    jae .set_expando_real
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r12d
    shl rax, 7
    lea r8, [r9 + rax]
    mov eax, [r8 + NODE_TAG_ID]
    cmp eax, TAG_VIDEO
    je .sm_chk
    cmp eax, TAG_AUDIO
    jne .set_expando_real
.sm_chk:
    mov [rsp + 16], r8
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_currentTime_k]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .sm_muted
    mov rdi, r15
    call val_to_f64
    mulsd xmm0, [rel es_f64_1000]
    cvttsd2si edx, xmm0
    mov r8, [rsp + 16]
    mov edi, [r8 + NODE_IMG_INDEX]
    cmp edi, 4
    jb .sm_sk
    xor edi, edi
.sm_sk:
    mov esi, 3                  ; cmd=3 seek
    call mp4_video_control
    mov r8, [rbx + VM_DOC]
    mov dword [r8 + DOC_DIRTY], 1
    jmp .hit
.sm_muted:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_muted_k]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .set_expando_real
    mov rdi, r15
    call val_is_truthy
    mov edx, eax
    mov r8, [rsp + 16]
    mov edi, [r8 + NODE_IMG_INDEX]
    cmp edi, 4
    jb .sm_mt
    xor edi, edi
.sm_mt:
    mov esi, 5                  ; cmd=5 set mute
    call mp4_video_control
    mov r8, [rbx + VM_DOC]
    mov dword [r8 + DOC_DIRTY], 1
    jmp .hit

.set_expando_real:
    ; Store arbitrary property in node's expando HOBJ!
    mov rdi, rbx
    mov esi, r12d
    call vm_get_node_expando
    test eax, eax
    js .hit
    mov rdi, rbx
    mov esi, eax
    mov rdx, r13
    mov rcx, r14
    mov r8, r15
    call vm_hobj_set
    ; If setting el.onclick = fn, also mark node NFLAG_HAS_CLICK so GUI/click hits work!
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel s_onclick]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .hit
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    or dword [r9 + rcx + NODE_FLAGS], NFLAG_HAS_CLICK
.hit:
    mov eax, 1
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; es_dom_method(rdi=vm, rsi=pf, rdx=out_val) -> eax=1/0
; Handles insertBefore, replaceChild, cloneNode, remove, contains,
; removeAttribute, hasAttribute, setAttributeNS, removeAttributeNS,
; removeEventListener, dispatchEvent, matches, closest, getBoundingClientRect,
; querySelectorAll, getElementsByTagName, click, focus, blur
; ============================================================================
es_dom_method:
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
    mov r13, rdx
    mov r14, [r12 + PF_MPTR]
    mov r15, [r12 + PF_MLEN]
    mov eax, [r12 + PF_OBJ + VAL_DATA]
    mov [rsp + 32], eax         ; node_idx

    ; appendChild(child)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_appendChild]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .dm_remch
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NODE
    jne .handled
    mov rdi, rbx
    mov esi, [rsp + 32]
    mov edx, [r12 + PF_ARGS + VAL_DATA]
    mov ecx, -1
    call es_dom_insert_before
    mov rdi, rbx
    mov esi, [rsp + 32]
    lea rdx, [rel s_childList]
    mov ecx, 9
    call vm_notify_mutation
    mov rdi, r13
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    jmp .handled

.dm_remch:
    ; removeChild(child)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_removeChild]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .dm_getattr
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NODE
    jne .handled
    mov rdi, [rbx + VM_DOC]
    mov esi, [rsp + 32]
    mov edx, [r12 + PF_ARGS + VAL_DATA]
    call dom_remove_child
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_DATA]
    call es_ce_on_disconnect
    mov rdi, rbx
    mov esi, [rsp + 32]
    lea rdx, [rel s_childList]
    mov ecx, 9
    call vm_notify_mutation
    mov rdi, r13
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    jmp .handled

.dm_getattr:
    ; getAttribute(name)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_getAttribute]
    mov ecx, 12
    call str_eq
    test eax, eax
    jz .dm_setattr
    mov rdi, r13
    call val_set_js_null
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [rbx + VM_DOC]
    mov esi, [rsp + 32]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    lea r8, [rsp + 16]
    lea r9, [rsp + 24]
    call dom_get_attr
    test eax, eax
    jz .handled
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov rax, [rsp + 16]
    mov [r13 + VAL_DATA], rax
    mov rax, [rsp + 24]
    mov [r13 + VAL_LEN], rax
    jmp .handled

.dm_setattr:
    ; setAttribute(name, val)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_setAttribute]
    mov ecx, 12
    call str_eq
    test eax, eax
    jz .dm_insbef
    cmp qword [r12 + PF_ARGC], 2
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp + 16]
    lea rcx, [rsp + 24]
    call val_to_str
    ; Capture old attribute value before dom_set_attr for Custom Element attributeChangedCallback!
    sub rsp, 16
    mov qword [rsp], 0
    mov qword [rsp + 8], 0
    mov rdi, [rbx + VM_DOC]
    mov esi, [rsp + 16 + 32]
    mov rdx, [rsp + 16]
    mov rcx, [rsp + 16 + 8]
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jnz .dsa_old_ok
    mov qword [rsp], 0
    mov qword [rsp + 8], 0
.dsa_old_ok:
    mov rdi, [rbx + VM_DOC]
    mov esi, [rsp + 16 + 32]
    mov rdx, [rsp + 16]
    mov rcx, [rsp + 16 + 8]
    mov r8, [rsp + 16 + 16]
    mov r9, [rsp + 16 + 24]
    call dom_set_attr
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    ; Fire Custom Element attributeChangedCallback(name, oldVal, newVal)
    mov rdi, rbx
    mov esi, [rsp + 16 + 32]
    mov rdx, [rsp + 16]
    mov rcx, [rsp + 16 + 8]
    mov r8, [rsp]
    mov r9, [rsp + 8]
    push qword [rsp + 16 + 24]
    push qword [rsp + 24 + 16]
    call es_ce_on_attr
    add rsp, 32
    jmp .handled

.dm_insbef:
    ; attachShadow(init)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_attachShadow_es]
    mov ecx, 12
    call str_eq
    test eax, eax
    jz .dm_insbef2
    mov rdi, rbx
    mov esi, [rsp + 32]
    mov rdx, r13
    mov rcx, r12
    call vm_attach_shadow
    jmp .handled
.dm_insbef2:
    ; insertBefore(newNode, refNode)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_insertBefore]
    mov ecx, 12
    call str_eq
    test eax, eax
    jz .dm_repl
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NODE
    jne .handled
    mov ecx, -1
    cmp qword [r12 + PF_ARGC], 2
    jb .dib_go
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_NODE
    jne .dib_go
    mov ecx, [r12 + PF_ARGS + VAL_SIZE + VAL_DATA]
.dib_go:
    mov rdi, rbx
    mov esi, [rsp + 32]
    mov edx, [r12 + PF_ARGS + VAL_DATA]
    call es_dom_insert_before
    mov rdi, r13
    lea rsi, [r12 + PF_ARGS]
    call val_copy
    jmp .handled

.dm_repl:
    ; replaceChild(newNode, oldNode)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_replaceChild]
    mov ecx, 12
    call str_eq
    test eax, eax
    jz .dm_clone
    cmp qword [r12 + PF_ARGC], 2
    jb .handled
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NODE
    jne .handled
    cmp dword [r12 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_NODE
    jne .handled
    mov rdi, rbx
    mov esi, [rsp + 32]
    mov edx, [r12 + PF_ARGS + VAL_DATA]
    mov ecx, [r12 + PF_ARGS + VAL_SIZE + VAL_DATA]
    call es_dom_insert_before
    mov rdi, [rbx + VM_DOC]
    mov esi, [rsp + 32]
    mov edx, [r12 + PF_ARGS + VAL_SIZE + VAL_DATA]
    call dom_remove_child
    mov rdi, rbx
    mov esi, [r12 + PF_ARGS + VAL_SIZE + VAL_DATA]
    call es_ce_on_disconnect
    mov rdi, r13
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    call val_copy
    jmp .handled

.dm_clone:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_cloneNode]
    mov ecx, 9
    call str_eq
    test eax, eax
    jz .dm_rem
    xor edx, edx
    cmp qword [r12 + PF_ARGC], 1
    jb .dcl_go
    lea rdi, [r12 + PF_ARGS]
    call val_is_truthy
    mov edx, eax
.dcl_go:
    mov rdi, rbx
    mov esi, [rsp + 32]
    call _es_clone_node_with_tpl
    test eax, eax
    js .handled
    mov dword [r13 + VAL_TYPE], JVT_NODE
    mov [r13 + VAL_DATA], rax
    jmp .handled

.dm_rem:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_remove]
    mov ecx, 6
    call str_eq
    test eax, eax
    jz .dm_cont
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, dword [rsp + 32]
    shl rcx, 7
    mov esi, [r9 + rcx + NODE_PARENT]
    test esi, esi
    js .handled
    mov rdi, r8
    mov edx, [rsp + 32]
    call dom_remove_child
    mov rdi, rbx
    mov esi, [rsp + 32]
    call es_ce_on_disconnect
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    jmp .handled

.dm_cont:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_contains]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .dm_remattr
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .dco_b
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NODE
    jne .dco_b
    mov ecx, [r12 + PF_ARGS + VAL_DATA]
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
.dco_l:
    test ecx, ecx
    js .dco_b
    cmp ecx, [rsp + 32]
    je .dco_y
    movsxd rdx, ecx
    shl rdx, 7
    mov ecx, [r9 + rdx + NODE_PARENT]
    jmp .dco_l
.dco_y:
    mov eax, 1
.dco_b:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled

.dm_remattr:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_removeAttribute]
    mov ecx, 15
    call str_eq
    test eax, eax
    jz .dm_hasattr
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    ; Unlink matching DomAttr from node's attr chain
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    mov r10, [r8 + DOC_ATTRS_PTR]
    movsxd rax, dword [rsp + 32]
    shl rax, 7
    lea r11, [r9 + rax + NODE_FIRST_ATTR]
.dra_l:
    mov ecx, [r11]
    test ecx, ecx
    js .handled
    movsxd rdx, ecx
    shl rdx, 5
    push r10
    push r11
    push rdx
    mov rdi, [r10 + rdx + ATTR_NAME_PTR]
    mov esi, [r10 + rdx + ATTR_NAME_LEN]
    mov rdx, [rsp + 24]
    mov rcx, [rsp + 24 + 8]
    call str_eq_ci
    pop rdx
    pop r11
    pop r10
    test eax, eax
    jnz .dra_un
    lea r11, [r10 + rdx + ATTR_NEXT]
    jmp .dra_l
.dra_un:
    ; Capture old attribute value before unlinking for Custom Element attributeChangedCallback(name, oldVal, null)
    mov r8, [r10 + rdx + ATTR_VAL_PTR]
    mov r9, [r10 + rdx + ATTR_VAL_LEN]
    mov eax, [r10 + rdx + ATTR_NEXT]
    mov [r11], eax
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    mov rdi, rbx
    mov esi, [rsp + 32]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    push qword 0                ; new_l = 0
    push qword 0                ; new_p = 0 -> null!
    call es_ce_on_attr
    add rsp, 16
    jmp .handled

.dm_hasattr:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_hasAttributes]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .dm_hasattr_one
    xor eax, eax
    mov r8, [rbx + VM_DOC]
    mov ecx, [rsp + 32]
    cmp ecx, [r8 + DOC_NODE_COUNT]
    jae .dha_b
    mov r9, [r8 + DOC_NODES_PTR]
    shl rcx, 7
    cmp dword [r9 + rcx + NODE_TYPE], NODE_ELEMENT
    jne .dha_b
    cmp dword [r9 + rcx + NODE_FIRST_ATTR], 0
    setge al
    movzx eax, al
    jmp .dha_b
.dm_hasattr_one:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_hasAttribute]
    mov ecx, 12
    call str_eq
    test eax, eax
    jz .dm_satns
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .dha_b
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [rbx + VM_DOC]
    mov esi, [rsp + 32]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    xor r8d, r8d
    xor r9d, r9d
    call dom_get_attr
.dha_b:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled

.dm_satns:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_setAttributeNS]
    mov ecx, 14
    call str_eq
    test eax, eax
    jz .dm_remns
    cmp qword [r12 + PF_ARGC], 3
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE*2]
    lea rdx, [rsp + 16]
    lea rcx, [rsp + 24]
    call val_to_str
    ; Capture old attribute value before dom_set_attr for Custom Element attributeChangedCallback!
    sub rsp, 16
    mov qword [rsp], 0
    mov qword [rsp + 8], 0
    mov rdi, [rbx + VM_DOC]
    mov esi, [rsp + 16 + 32]
    mov rdx, [rsp + 16]
    mov rcx, [rsp + 16 + 8]
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jnz .dsans_old_ok
    mov qword [rsp], 0
    mov qword [rsp + 8], 0
.dsans_old_ok:
    mov rdi, [rbx + VM_DOC]
    mov esi, [rsp + 16 + 32]
    mov rdx, [rsp + 16]
    mov rcx, [rsp + 16 + 8]
    mov r8, [rsp + 16 + 16]
    mov r9, [rsp + 16 + 24]
    call dom_set_attr
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    ; Fire Custom Element attributeChangedCallback(name, oldVal, newVal)
    mov rdi, rbx
    mov esi, [rsp + 16 + 32]
    mov rdx, [rsp + 16]
    mov rcx, [rsp + 16 + 8]
    mov r8, [rsp]
    mov r9, [rsp + 8]
    push qword [rsp + 16 + 24]
    push qword [rsp + 24 + 16]
    call es_ce_on_attr
    add rsp, 32
    jmp .handled

.dm_remns:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_remAttributeNS]
    mov ecx, 17
    call str_eq
    test eax, eax
    jnz .handled

    ; removeEventListener(type, fn, opts)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_removeEvLst]
    mov ecx, 19
    call str_eq
    test eax, eax
    jz .dm_disp
    mov rdi, rbx
    mov esi, [rsp + 32]
    mov rdx, r12
    call es_remove_ev_listener
    jmp .handled

.dm_disp:
    ; dispatchEvent(ev)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_dispatchEvent]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .dm_click
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    mov esi, [rsp + 32]
    lea rdx, [r12 + PF_ARGS]
    call es_dispatch_event
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled

.dm_click:
    ; el.click() -> synthesize bubbling click Event and dispatch!
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_click]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .dm_matches
    mov rdi, rbx
    call vm_hobj_new
    mov r14d, eax
    imul rcx, r14, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_EVENT
    ; Link event.__proto__ = Event.prototype (VM_PROTO_EVT)
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_PROTO_EVT]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_dunder_proto]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_define
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel s_click]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 5
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_type]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov qword [rsp + VAL_DATA], 1
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_bubbles]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_cancelable]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], r14
    mov rdi, rbx
    mov esi, [rsp + 32]
    mov rdx, rsp
    call es_dispatch_event
    jmp .handled

.dm_matches:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_matches]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .dm_closest
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .dm_mb
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [rbx + VM_DOC]
    mov esi, [rsp + 32]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    call dom_node_matches_simple
.dm_mb:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .handled

.dm_closest:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_closest]
    mov ecx, 7
    call str_eq
    test eax, eax
    jz .dm_bcr
    mov rdi, r13
    call val_set_js_null
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov r14d, [rsp + 32]
.dcl_l:
    test r14d, r14d
    js .handled
    mov rdi, [rbx + VM_DOC]
    mov esi, r14d
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    call dom_node_matches_simple
    test eax, eax
    jnz .dcl_hit
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r14d
    shl rax, 7
    mov r14d, [r9 + rax + NODE_PARENT]
    jmp .dcl_l
.dcl_hit:
    mov dword [r13 + VAL_TYPE], JVT_NODE
    mov [r13 + VAL_DATA], r14
    jmp .handled

.dm_bcr:
    ; getBoundingClientRect() -> {x:0, y:0, top:0, left:0, right:100, bottom:30, width:100, height:30}
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_getBCR]
    mov ecx, 21
    call str_eq
    test eax, eax
    jz .dm_qsa
    mov rdi, rbx
    call vm_hobj_new
    mov r14d, eax
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov qword [rsp + VAL_DATA], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_x]
    mov ecx, 1
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_y]
    mov ecx, 1
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_top]
    mov ecx, 3
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_left]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
    mov qword [rsp + VAL_DATA], 100
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_width]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_right]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_set
    mov qword [rsp + VAL_DATA], 30
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_height]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_bottom]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    jmp .handled

.dm_qsa:
    ; el.querySelectorAll(sel) & el.getElementsByTagName(tag) — real W3C subtree DFS!
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_querySelectorAll]
    mov ecx, 16
    call str_eq
    test eax, eax
    jnz .dm_qsa_go
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_getElsByTag]
    mov ecx, 20
    call str_eq
    test eax, eax
    jz .dm_fb
.dm_qsa_go:
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov [rsp + 36], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, rbx
    mov esi, [rsp + 32]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    mov r8d, [rsp + 36]
    mov r9d, 16384
    call es_dom_qsa_subtree
    jmp .handled

.dm_fb:
    ; el.querySelector(sel)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_querySelector]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .dm_getroot
    mov rdi, r13
    call val_set_js_null
    cmp qword [r12 + PF_ARGC], 1
    jb .handled
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    ; Special case: parsedDoc.querySelector("template") on NODE_FRAGMENT returns self (htmx!)
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [rel s_template]
    mov ecx, 8
    call str_eq
    test eax, eax
    jz .dqs_normal
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, dword [rsp + 32]
    shl rax, 7
    cmp dword [r9 + rax + NODE_TYPE], NODE_FRAGMENT
    jne .dqs_normal
    mov eax, [rsp + 32]
    mov dword [r13 + VAL_TYPE], JVT_NODE
    mov [r13 + VAL_DATA], rax
    jmp .handled
.dqs_normal:
    ; Walk this element/ShadowRoot/DocumentFragment's own subtree (works on attached, detached, and Shadow DOM!)
    mov rdi, rbx
    mov esi, 2
    call vm_harr_new
    test eax, eax
    js .handled
    mov r14d, eax               ; temp arr_id
    mov rdi, rbx
    mov esi, [rsp + 32]
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    mov r8d, r14d
    mov r9d, 1                  ; max_count = 1
    call es_dom_qsa_subtree
    mov rax, r14
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    cmp dword [r11 +  rax + HARR_LEN], 0
    pop r11
    je .handled
    mov rdi, rbx
    mov esi, r14d
    xor edx, edx
    mov rcx, r13
    call vm_harr_get
    jmp .handled

.dm_getroot:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_getRootNode]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .dm_fb_real
    mov r8d, [rsp + 32]
    mov r9, [rbx + VM_DOC]
    mov r10, [r9 + DOC_NODES_PTR]
.dgr_up:
    movsxd rdx, r8d
    shl rdx, 7
    mov eax, [r10 + rdx + NODE_PARENT]
    test eax, eax
    js .dgr_top
    mov r8d, eax
    jmp .dgr_up
.dgr_top:
    test r8d, r8d
    jz .dgr_doc
    mov dword [r13 + VAL_TYPE], JVT_NODE
    mov [r13 + VAL_DATA], r8
    jmp .handled
.dgr_doc:
    mov dword [r13 + VAL_TYPE], JVT_OBJ
    mov qword [r13 + VAL_DATA], OBJ_DOCUMENT
    jmp .handled

.dm_fb_real:
    ; HTMLMediaElement methods on <video> / <audio>: play(), pause()
    mov r8, [rbx + VM_DOC]
    mov eax, [rsp + 32]
    cmp eax, [r8 + DOC_NODE_COUNT]
    jae .dm_fb_focus
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, eax
    shl rcx, 7
    lea r8, [r9 + rcx]
    mov eax, [r8 + NODE_TAG_ID]
    cmp eax, TAG_VIDEO
    je .dm_med
    cmp eax, TAG_AUDIO
    jne .dm_fb_focus
.dm_med:
    mov [rsp + 40], r8
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_play_k]
    mov ecx, 4
    call str_eq
    test eax, eax
    jz .dm_med_pause
    mov esi, 1                  ; cmd=1 play
    jmp .dm_med_go
.dm_med_pause:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_pause_k]
    mov ecx, 5
    call str_eq
    test eax, eax
    jz .dm_med_cpt
    mov esi, 2                  ; cmd=2 pause
    jmp .dm_med_go
.dm_med_cpt:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_canPlayType_k]
    mov ecx, 11
    call str_eq
    test eax, eax
    jz .dm_fb_focus
    ; HTMLMediaElement.prototype.canPlayType(mime) -> "probably" if supported by pure-ASM H.264/MP4/AAC/VP8/WebM decoders, else ""
    xor eax, eax
    cmp qword [r12 + PF_ARGC], 1
    jb .dm_cpt_ret
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call mse_is_type_supported
.dm_cpt_ret:
    mov dword [r13 + VAL_TYPE], JVT_STR
    test eax, eax
    jz .dm_cpt_no
    lea rax, [rel s_probably_k]
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 8
    jmp .handled
.dm_cpt_no:
    lea rax, [rel s_empty_k]
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
    jmp .handled
.dm_med_go:
    mov r8, [rsp + 40]
    mov edi, [r8 + NODE_IMG_INDEX]
    cmp edi, 4
    jb .dm_med_sl
    xor edi, edi
.dm_med_sl:
    xor edx, edx
    push rsi
    call mp4_video_control
    pop rsi
    mov r8, [rbx + VM_DOC]
    mov dword [r8 + DOC_DIRTY], 1
    cmp esi, 1                  ; play() returns a resolved Promise per HTMLMediaElement spec!
    jne .handled
    mov rdi, rsp
    call val_set_null
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, r13
    call vm_promise_wrap
    jmp .handled

.dm_fb_focus:
    ; focus() / blur() -> no-op success
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_focus]
    mov ecx, 5
    call str_eq
    test eax, eax
    jnz .handled
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel s_blur]
    mov ecx, 4
    call str_eq
    test eax, eax
    jnz .handled
    ; Expando method on node?
    mov rdi, rbx
    mov esi, [rsp + 32]
    call vm_get_node_expando
    test eax, eax
    js .miss
    mov rdi, rbx
    mov esi, eax
    mov rdx, r14
    mov rcx, r15
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .miss
    cmp dword [rsp + VAL_TYPE], JVT_FN
    je .dm_call_exp
    cmp dword [rsp + VAL_TYPE], JVT_NATIVE_FN
    jne .miss
.dm_call_exp:
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [r12 + PF_OBJ]
    lea rcx, [r12 + PF_ARGS]
    mov r8d, [r12 + PF_ARGC]
    mov r9, r13
    call js_call_val

.handled:
    mov eax, 1
    jmp .ret
.miss:
    xor eax, eax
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
; es_qsa_split(rdi=doc, rsi=sel_ptr, rdx=sel_len, rcx=out_ids, r8d=max_ids) -> rax=count
; Splits comma-separated CSS selector lists (respecting [...] and quotes),
; calls dom_query_selector_all for each sub-selector, and deduplicates node IDs.
; ============================================================================
es_qsa_split:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 1088               ; [rsp..1023]=tmp_ids[256], [rsp+1024..]=locals
    mov [rsp + 1024], rdi       ; doc
    mov rbx, rsi                ; sel_ptr
    mov r12, rdx                ; sel_len
    mov [rsp + 1032], rcx       ; out_ids
    mov [rsp + 1040], r8d       ; max_ids
    xor r15d, r15d              ; total unique count

    xor r13, r13                ; start idx
.qs_chunk:
    cmp r13, r12
    jae .qs_done
    ; Scan to next top-level ',' (outside [...] and quotes)
    mov r14, r13
    xor ecx, ecx                ; bracket depth
    xor edx, edx                ; quote char (0, '\'', '"')
.qs_scan:
    cmp r14, r12
    jae .qs_found_end
    movzx eax, byte [rbx + r14]
    test edx, edx
    jnz .qs_in_q
    cmp al, 39                  ; '\''
    je .qs_open_q
    cmp al, '"'
    je .qs_open_q
    cmp al, '['
    je .qs_inc_b
    cmp al, ']'
    je .qs_dec_b
    cmp al, ','
    jne .qs_next_c
    test ecx, ecx
    jz .qs_found_end
    jmp .qs_next_c
.qs_open_q:
    mov edx, eax
    jmp .qs_next_c
.qs_in_q:
    cmp eax, edx
    jne .qs_next_c
    xor edx, edx
    jmp .qs_next_c
.qs_inc_b:
    inc ecx
    jmp .qs_next_c
.qs_dec_b:
    test ecx, ecx
    jz .qs_next_c
    dec ecx
.qs_next_c:
    inc r14
    jmp .qs_scan

.qs_found_end:
    ; Sub-selector is [rbx + r13 .. rbx + r14); trim whitespace
    mov rsi, r13
    mov rdi, r14
.qs_tl:
    cmp rsi, rdi
    jae .qs_adv
    movzx eax, byte [rbx + rsi]
    cmp al, ' '
    je .qs_tl_i
    cmp al, 9
    je .qs_tl_i
    cmp al, 10
    je .qs_tl_i
    cmp al, 13
    je .qs_tl_i
    jmp .qs_tr
.qs_tl_i:
    inc rsi
    jmp .qs_tl
.qs_tr:
    cmp rdi, rsi
    jbe .qs_adv
    movzx eax, byte [rbx + rdi - 1]
    cmp al, ' '
    je .qs_tr_d
    cmp al, 9
    je .qs_tr_d
    cmp al, 10
    je .qs_tr_d
    cmp al, 13
    je .qs_tr_d
    jmp .qs_run
.qs_tr_d:
    dec rdi
    jmp .qs_tr

.qs_run:
    mov rdx, rdi
    sub rdx, rsi
    test rdx, rdx
    jz .qs_adv
    lea rsi, [rbx + rsi]
    ; Fast-path: single selector (no comma) -> write directly into out_ids up to full max_ids!
    test r13, r13
    jnz .qs_multi
    cmp r14, r12
    jb .qs_multi
    mov rdi, [rsp + 1024]
    mov rcx, [rsp + 1032]       ; out_ids
    mov r8d, [rsp + 1040]       ; max_ids
    call dom_query_selector_all
    mov r15, rax
    jmp .qs_done
.qs_multi:
    mov rdi, [rsp + 1024]
    mov rcx, rsp                ; tmp_ids[256]
    mov r8d, 256
    call dom_query_selector_all
    ; Merge unique matches into out_ids
    xor ecx, ecx
    mov r8, [rsp + 1032]        ; out_ids
    mov r9d, [rsp + 1040]       ; max_ids
.qs_m:
    cmp rcx, rax
    jae .qs_adv
    cmp r15d, r9d
    jae .qs_done
    mov edx, [rsp + rcx*4]
    ; Deduplicate
    xor r10d, r10d
.qs_dup:
    cmp r10d, r15d
    jae .qs_add
    cmp [r8 + r10*4], edx
    je .qs_mn
    inc r10d
    jmp .qs_dup
.qs_add:
    mov [r8 + r15*4], edx
    inc r15d
.qs_mn:
    inc rcx
    jmp .qs_m

.qs_adv:
    lea r13, [r14 + 1]
    jmp .qs_chunk

.qs_done:
    mov eax, r15d
    add rsp, 1088
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Real DOM Event Listener Registry & Capturing/Target/Bubbling Dispatcher
; ============================================================================

; es_add_ev_listener(rdi=vm, esi=node_id (-1=doc, -2=win), rdx=pf)
es_add_ev_listener:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 32
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    cmp qword [r13 + PF_ARGC], 2
    jb .done
    cmp dword [r13 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_FN
    jne .done
    mov rdi, rbx
    lea rsi, [r13 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    ; Parse capture / once from optional arg 2
    xor r14d, r14d
    cmp qword [r13 + PF_ARGC], 3
    jb .find_slot
    cmp dword [r13 + PF_ARGS + VAL_SIZE*2 + VAL_TYPE], JVT_BOOL
    jne .chk_opt_obj
    cmp qword [r13 + PF_ARGS + VAL_SIZE*2 + VAL_DATA], 0
    je .find_slot
    or r14d, 1
    jmp .find_slot
.chk_opt_obj:
    cmp dword [r13 + PF_ARGS + VAL_SIZE*2 + VAL_TYPE], JVT_HOBJ
    jne .find_slot
    mov rdi, rbx
    mov esi, [r13 + PF_ARGS + VAL_SIZE*2 + VAL_DATA]
    lea rdx, [rel s_capture]
    mov ecx, 7
    lea r8, [rsp + 16]
    call vm_hobj_get
    test eax, eax
    jz .chk_once
    lea rdi, [rsp + 16]
    call val_is_truthy
    test eax, eax
    jz .chk_once
    or r14d, 1
.chk_once:
    mov rdi, rbx
    mov esi, [r13 + PF_ARGS + VAL_SIZE*2 + VAL_DATA]
    lea rdx, [rel s_once]
    mov ecx, 4
    lea r8, [rsp + 16]
    call vm_hobj_get
    test eax, eax
    jz .find_slot
    lea rdi, [rsp + 16]
    call val_is_truthy
    test eax, eax
    jz .find_slot
    or r14d, 2
.find_slot:
    ; O(1) fast path: append at VM_EV_LST_COUNT if below capacity (avoids O(N^2) scan!)
    mov ecx, [rbx + VM_EV_LST_COUNT]
    cmp ecx, VM_MAX_EV_LSTS
    jae .fs_scan
    imul rax, rcx, EVL_SIZE
    cmp dword [rbx + VM_EV_LSTS_OFF + rax + EVL_ACTIVE], 0
    je .claim
.fs_scan:
    xor ecx, ecx
.fs_l:
    cmp ecx, VM_MAX_EV_LSTS
    jae .done
    imul rax, rcx, EVL_SIZE
    cmp dword [rbx + VM_EV_LSTS_OFF + rax + EVL_ACTIVE], 0
    je .claim
    inc ecx
    jmp .fs_l
.claim:
    lea r8, [rbx + VM_EV_LSTS_OFF + rax]
    mov [r8 + EVL_NODE], r12d
    mov edx, [r13 + PF_ARGS + VAL_SIZE + VAL_DATA]
    mov [r8 + EVL_FN], edx
    mov [r8 + EVL_FLAGS], r14d
    mov rax, [rsp]
    mov [r8 + EVL_TYPE_PTR], rax
    mov eax, [rsp + 8]
    mov [r8 + EVL_TYPE_LEN], eax
    mov dword [r8 + EVL_ACTIVE], 1
    inc ecx
    cmp ecx, [rbx + VM_EV_LST_COUNT]
    jbe .mark_click
    mov [rbx + VM_EV_LST_COUNT], ecx
.mark_click:
    test r12d, r12d
    js .done
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    or dword [r9 + rcx + NODE_FLAGS], NFLAG_HAS_CLICK
.done:
    add rsp, 32
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; es_remove_ev_listener(rdi=vm, esi=node_id, rdx=pf)
es_remove_ev_listener:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 16
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    cmp qword [r13 + PF_ARGC], 2
    jb .done
    cmp dword [r13 + PF_ARGS + VAL_SIZE + VAL_TYPE], JVT_FN
    jne .done
    mov rdi, rbx
    lea rsi, [r13 + PF_ARGS]
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov r14d, [r13 + PF_ARGS + VAL_SIZE + VAL_DATA]
    xor ecx, ecx
.rl_l:
    cmp ecx, [rbx + VM_EV_LST_COUNT]
    jae .done
    imul rax, rcx, EVL_SIZE
    lea r8, [rbx + VM_EV_LSTS_OFF + rax]
    cmp dword [r8 + EVL_ACTIVE], 0
    je .rl_n
    cmp [r8 + EVL_NODE], r12d
    jne .rl_n
    cmp [r8 + EVL_FN], r14d
    jne .rl_n
    push rcx
    push r8
    mov rdi, [r8 + EVL_TYPE_PTR]
    mov esi, [r8 + EVL_TYPE_LEN]
    mov rdx, [rsp + 16]
    mov rcx, [rsp + 16 + 8]
    call str_eq_ci
    pop r8
    pop rcx
    test eax, eax
    jz .rl_n
    mov dword [r8 + EVL_ACTIVE], 0
.rl_n:
    inc ecx
    jmp .rl_l
.done:
    add rsp, 16
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; es_dispatch_event(rdi=vm, esi=target_node_id, rdx=ev_val_ptr) -> eax = !defaultPrevented
; Full W3C 3-phase event dispatch: Capture -> Target -> Bubble!
es_dispatch_event:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..255]=path[64] (dwords, target at [0], ancestors up to doc=-1, win=-2)
    ; [rsp+256]=path_len, [rsp+260]=ev_obj_id, [rsp+264]=type_ptr, [rsp+272]=type_len
    ; [rsp+280]=bubbles, [rsp+288..311]=tmp_val, [rsp+312..335]=ret_val, [rsp+336..359]=this_tmp
    sub rsp, 368
    mov rbx, rdi
    mov r12d, esi               ; target node_id
    mov r13, rdx                ; ev_val_ptr
    cmp dword [r13 + VAL_TYPE], JVT_HOBJ
    jne .ret_true
    mov eax, [r13 + VAL_DATA]
    mov [rsp + 260], eax

    ; Read ev.type and ev.bubbles
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_type]
    mov ecx, 4
    lea r8, [rsp + 288]
    call vm_hobj_get
    test eax, eax
    jz .ret_true
    mov rdi, rbx
    lea rsi, [rsp + 288]
    lea rdx, [rsp + 264]
    lea rcx, [rsp + 272]
    call val_to_str

    mov dword [rsp + 280], 0
    mov rdi, rbx
    mov esi, [rsp + 260]
    lea rdx, [rel s_bubbles]
    mov ecx, 7
    lea r8, [rsp + 288]
    call vm_hobj_get
    test eax, eax
    jz .set_tgt
    lea rdi, [rsp + 288]
    call val_is_truthy
    mov [rsp + 280], eax

.set_tgt:
    ; Set ev.target = target_node (or document/window)
    call .make_node_val_r12
    mov rdi, rbx
    mov esi, [rsp + 260]
    lea rdx, [rel s_target]
    mov ecx, 6
    lea r8, [rsp + 336]
    call vm_hobj_set

    ; Build propagation path: path[0]=target, ..., doc (-1), win (-2)
    xor r14d, r14d
    mov ecx, r12d
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
.build_path:
    cmp r14d, 60
    jae .path_add_dw
    test ecx, ecx
    js .path_add_dw
    mov [rsp + r14*4], ecx
    inc r14d
    movsxd rax, ecx
    shl rax, 7
    mov edx, [r9 + rax + NODE_PARENT]
    test edx, edx
    jns .bp_next
    ; Cross shadow boundary to host element if ShadowRoot!
    push r8
    push r9
    mov rdi, r8
    mov esi, ecx
    call dom_get_shadow_host
    pop r9
    pop r8
    mov edx, eax
.bp_next:
    mov ecx, edx
    jmp .build_path
.path_add_dw:
    cmp r12d, -1
    je .add_doc_only
    cmp r12d, -2
    je .add_win_only
    mov dword [rsp + r14*4], -1 ; document
    inc r14d
    mov dword [rsp + r14*4], -2 ; window
    inc r14d
    jmp .path_ready
.add_doc_only:
    mov dword [rsp + r14*4], -1
    inc r14d
    mov dword [rsp + r14*4], -2
    inc r14d
    jmp .path_ready
.add_win_only:
    mov dword [rsp + r14*4], -2
    inc r14d
.path_ready:
    mov [rsp + 256], r14d

    ; Phase 1: Capture (from path[len-1] down to path[1], capture listeners only)
    mov r15d, r14d
    dec r15d
.cap_loop:
    cmp r15d, 0
    jle .target_phase
    mov edi, [rsp + r15*4]
    mov esi, 1                  ; capture_only = 1
    call .fire_node_listeners
    call .is_stopped
    test eax, eax
    jnz .finish
    dec r15d
    jmp .cap_loop

.target_phase:
    ; Phase 2: Target (path[0], both capture & bubble listeners + expando onclick!)
    mov edi, [rsp]
    mov esi, 2                  ; all listeners on target
    call .fire_node_listeners
    ; Also fire el.onclick expando if click event!
    cmp qword [rsp + 272], 5
    jne .chk_bubble
    mov rdi, [rsp + 264]
    mov rsi, 5
    lea rdx, [rel s_click]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jz .chk_bubble
    mov edi, [rsp]
    test edi, edi
    js .chk_bubble
    mov rdi, rbx
    mov esi, [rsp]
    call vm_get_node_expando
    test eax, eax
    js .chk_bubble
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_onclick]
    mov ecx, 7
    lea r8, [rsp + 288]
    call vm_hobj_get
    test eax, eax
    jz .chk_bubble
    cmp dword [rsp + 288 + VAL_TYPE], JVT_FN
    jne .chk_bubble
    mov r12d, [rsp]
    call .make_node_val_r12
    mov rdi, rbx
    lea rsi, [rsp + 288]
    lea rdx, [rsp + 336]
    mov rcx, r13
    mov r8d, 1
    lea r9, [rsp + 312]
    call js_call_val

.chk_bubble:
    cmp dword [rsp + 280], 0
    je .finish
    call .is_stopped
    test eax, eax
    jnz .finish
    ; Phase 3: Bubble (path[1] up to path[len-1], non-capture listeners!)
    mov r15d, 1
.bub_loop:
    cmp r15d, [rsp + 256]
    jae .finish
    mov edi, [rsp + r15*4]
    xor esi, esi                ; bubble_only = 0
    call .fire_node_listeners
    call .is_stopped
    test eax, eax
    jnz .finish
    inc r15d
    jmp .bub_loop

.finish:
    mov rdi, rbx
    call vm_drain_microtasks
    ; Return !ev.defaultPrevented
    mov rdi, rbx
    mov esi, [rsp + 260]
    lea rdx, [rel s_defaultPrevented]
    mov ecx, 16
    lea r8, [rsp + 288]
    call vm_hobj_get
    test eax, eax
    jz .ret_true
    lea rdi, [rsp + 288]
    call val_is_truthy
    xor eax, 1
    jmp .ret
.ret_true:
    mov eax, 1
.ret:
    add rsp, 368
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; Local helper: .make_node_val_r12 -> writes JsVal into [rsp+8+336]
.make_node_val_r12:
    cmp r12d, -1
    je .mnv_doc
    cmp r12d, -2
    je .mnv_win
    mov dword [rsp + 8 + 336 + VAL_TYPE], JVT_NODE
    mov [rsp + 8 + 336 + VAL_DATA], r12
    ret
.mnv_doc:
    mov dword [rsp + 8 + 336 + VAL_TYPE], JVT_OBJ
    mov qword [rsp + 8 + 336 + VAL_DATA], OBJ_DOCUMENT
    ret
.mnv_win:
    mov dword [rsp + 8 + 336 + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_WINDOW_OBJ]
    mov [rsp + 8 + 336 + VAL_DATA], rax
    ret

; Local helper: .is_stopped -> eax=1 if ev.__stopped is truthy
.is_stopped:
    mov rdi, rbx
    mov esi, [rsp + 8 + 260]
    lea rdx, [rel s_dunder_stopped]
    mov ecx, 9
    lea r8, [rsp + 8 + 288]
    call vm_hobj_get
    test eax, eax
    jz .is_no
    lea rdi, [rsp + 8 + 288]
    call val_is_truthy
    ret
.is_no:
    xor eax, eax
    ret

; Local helper: .fire_node_listeners(edi=node_id, esi=phase_mode: 0=bubble, 1=capture, 2=target_all)
.fire_node_listeners:
    push r12
    push r14
    push r15
    mov r12d, edi
    mov r14d, esi
    ; Update ev.currentTarget
    mov rax, r12
    cmp r12d, -1
    je .fnl_ct_d
    cmp r12d, -2
    je .fnl_ct_w
    mov dword [rsp + 32 + 336 + VAL_TYPE], JVT_NODE
    mov [rsp + 32 + 336 + VAL_DATA], r12
    jmp .fnl_ct_s
.fnl_ct_d:
    mov dword [rsp + 32 + 336 + VAL_TYPE], JVT_OBJ
    mov qword [rsp + 32 + 336 + VAL_DATA], OBJ_DOCUMENT
    jmp .fnl_ct_s
.fnl_ct_w:
    mov dword [rsp + 32 + 336 + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_WINDOW_OBJ]
    mov [rsp + 32 + 336 + VAL_DATA], rax
.fnl_ct_s:
    mov rdi, rbx
    mov esi, [rsp + 32 + 260]
    lea rdx, [rel s_currentTarget]
    mov ecx, 13
    lea r8, [rsp + 32 + 336]
    call vm_hobj_set

    xor r15d, r15d
.fnl_l:
    cmp r15d, [rbx + VM_EV_LST_COUNT]
    jae .fnl_done
    imul rax, r15, EVL_SIZE
    lea r8, [rbx + VM_EV_LSTS_OFF + rax]
    cmp dword [r8 + EVL_ACTIVE], 0
    je .fnl_n
    cmp [r8 + EVL_NODE], r12d
    jne .fnl_n
    ; Phase match check
    cmp r14d, 2
    je .fnl_tchk
    mov edx, [r8 + EVL_FLAGS]
    and edx, 1
    cmp edx, r14d
    jne .fnl_n
.fnl_tchk:
    push r8
    mov rdi, [r8 + EVL_TYPE_PTR]
    mov esi, [r8 + EVL_TYPE_LEN]
    mov rdx, [rsp + 8 + 32 + 264]
    mov rcx, [rsp + 8 + 32 + 272]
    call str_eq_ci
    pop r8
    test eax, eax
    jz .fnl_n
    ; Honor once flag
    test dword [r8 + EVL_FLAGS], 2
    jz .fnl_call
    mov dword [r8 + EVL_ACTIVE], 0
.fnl_call:
    mov dword [rsp + 32 + 288 + VAL_TYPE], JVT_FN
    mov eax, [r8 + EVL_FN]
    mov [rsp + 32 + 288 + VAL_DATA], rax
    mov rdi, rbx
    lea rsi, [rsp + 32 + 288]
    lea rdx, [rsp + 32 + 336]
    mov rcx, r13
    mov r8d, 1
    lea r9, [rsp + 32 + 312]
    call js_call_val
    ; Check stopImmediatePropagation
    mov rdi, rbx
    mov esi, [rsp + 32 + 260]
    lea rdx, [rel s_dunder_immstop]
    mov ecx, 9
    lea r8, [rsp + 32 + 288]
    call vm_hobj_get
    test eax, eax
    jz .fnl_n
    lea rdi, [rsp + 32 + 288]
    call val_is_truthy
    test eax, eax
    jnz .fnl_done
.fnl_n:
    inc r15d
    jmp .fnl_l
.fnl_done:
    pop r15
    pop r14
    pop r12
    ret

; ============================================================================
; es_rtc_poll_all(rdi=vm)
; Non-blockingly advances active WebRTC STUN/ICE/DTLS/SCTP state machines,
; updates iceConnectionState/connectionState/readyState, fires ondatachannel,
; and delivers incoming DataChannel messages to onmessage callbacks.
; ============================================================================
es_rtc_poll_all:
    cmp dword [rel g_rtc_peer_count], 0
    je .ret_fast
    cmp dword [rel g_rtc_polling], 0
    jne .ret_fast
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 1280               ; [0..23]=v1, [24..47]=v2, [48..71]=v3, [72..95]=v4, [96..1119]=rxbuf
    mov dword [rel g_rtc_polling], 1
    mov rbx, rdi                ; vm
    xor r12d, r12d              ; i = 0

.loop:
    cmp r12d, [rel g_rtc_peer_count]
    jae .done
    lea rax, [rel g_rtc_peer_hobjs]
    mov r13d, [rax + r12*4]     ; peer_hobj_id
    cmp r13d, VM_MAX_OBJS
    jae .next
    imul rcx, r13, HOBJ_SIZE
    lea r14, [rbx + VM_OBJS_OFF + rcx]
    test dword [r14 + HOBJ_FLAGS], OBJF_RTCPC
    jz .next
    mov r15d, [r14 + HOBJ_EXTRA] ; peer_id (0..3, or -1 if closed)
    test r15d, r15d
    js .next

    ; Non-blocking step (5 ms poll)
    mov edi, r15d
    mov esi, 5
    call webrtc_connect_step
    mov [rsp + 1200], eax       ; step_rc (<0 on DTLS fingerprint failure!)

    mov edi, r15d
    call webrtc_get_state
    mov [rsp + 1204], eax       ; rtc_state (0=new,1=connecting,2=open,3=closed)

    ; Determine state string
    cmp dword [rsp + 1200], 0
    jl .st_failed
    cmp eax, 0
    je .st_new
    cmp eax, 1
    je .st_conn_ing
    cmp eax, 2
    je .st_connected
    ; Closed (3)
    lea rsi, [rel s_closed]
    mov edx, 6
    jmp .set_st
.st_failed:
    lea rsi, [rel s_failed]
    mov edx, 6
    jmp .set_st
.st_new:
    lea rsi, [rel s_new]
    mov edx, 3
    jmp .set_st
.st_conn_ing:
    lea rsi, [rel s_connecting]
    mov edx, 10
    jmp .set_st
.st_connected:
    lea rsi, [rel s_connected]
    mov edx, 9
.set_st:
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rsi
    mov [rsp + VAL_LEN], rdx
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_connState]
    mov ecx, 15
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_iceConnState]
    mov ecx, 18
    mov r8, rsp
    call vm_hobj_set

    ; Only pump DataChannel if state == OPEN (2)
    cmp dword [rsp + 1204], 2
    jne .next

    ; Check if peer.__dc already exists
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_dunder_dc]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .create_remote_dc
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    je .have_dc

.create_remote_dc:
    ; Create incoming RTCDataChannel for answerer & fire peer.ondatachannel({channel: dc})
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .next
    mov [rsp + 1208], eax       ; dc_hobj_id
    imul rcx, rax, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_RTCDC
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], r15
    ; peer.__dc = dc
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_dunder_dc]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
    ; Set dc.readyState = "open"
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel s_open]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 4
    mov rdi, rbx
    mov esi, [rsp + 1208]
    lea rdx, [rel s_readyState]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_set
    ; Fire peer.ondatachannel({channel: dc}) if set
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel s_ondatachannel]
    mov ecx, 13
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .poll_rx_dc
    cmp dword [rsp + VAL_TYPE], JVT_FN
    jne .poll_rx_dc
    ; Build event object { channel: dc }
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .poll_rx_dc
    mov [rsp + 1212], eax
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov ecx, [rsp + 1208]
    mov [rsp + 24 + VAL_DATA], rcx
    mov qword [rsp + 24 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_channel]
    mov ecx, 7
    lea r8, [rsp + 24]
    call vm_hobj_set
    ; arg0 = ev_obj in [rsp+24], this = peer in [rsp+48]
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 1212]
    mov [rsp + 24 + VAL_DATA], rax
    mov dword [rsp + 48 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 48 + VAL_DATA], r13
    mov rdi, rbx
    mov rsi, rsp                ; ondatachannel fn
    lea rdx, [rsp + 48]         ; this = peer
    lea rcx, [rsp + 24]         ; args = [ev]
    mov r8d, 1
    lea r9, [rsp + 72]          ; ret_out
    call js_call_val
    jmp .poll_rx_dc

.have_dc:
    mov eax, [rsp + VAL_DATA]
    mov [rsp + 1208], eax
    ; Ensure dc.readyState = "open"
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel s_open]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 4
    mov rdi, rbx
    mov esi, [rsp + 1208]
    lea rdx, [rel s_readyState]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_set
    ; Fire dc.onopen() once when transitioning to open!
    mov rdi, rbx
    mov esi, [rsp + 1208]
    lea rdx, [rel s_dunder_opened]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jnz .poll_rx_dc
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov qword [rsp + VAL_DATA], 1
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 1208]
    lea rdx, [rel s_dunder_opened]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, [rsp + 1208]
    lea rdx, [rel s_onopen]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .poll_rx_dc
    cmp dword [rsp + VAL_TYPE], JVT_FN
    jne .poll_rx_dc
    mov dword [rsp + 48 + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 1208]
    mov [rsp + 48 + VAL_DATA], rax
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 48]
    lea rcx, [rsp + 24]
    xor r8d, r8d
    lea r9, [rsp + 72]
    call js_call_val
    jmp .poll_rx_dc

.poll_rx_dc:
    ; Non-blocking receive (0 ms timeout)
    mov edi, r15d
    lea rsi, [rsp + 96]
    mov edx, 1020
    xor ecx, ecx
    call webrtc_recv
    test rax, rax
    jle .next
    ; Copy received message into VM arena
    mov rdi, rbx
    lea rsi, [rsp + 96]
    mov rdx, rax
    push rax
    call vm_arena_strdup
    pop rcx
    mov [rsp + 1216], rax       ; msg_ptr
    mov [rsp + 1224], rcx       ; msg_len
    ; Look up dc.onmessage
    mov rdi, rbx
    mov esi, [rsp + 1208]
    lea rdx, [rel s_onmessage]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .next
    cmp dword [rsp + VAL_TYPE], JVT_FN
    jne .next
    ; Build event { data: msg }
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .next
    mov [rsp + 1212], eax
    mov dword [rsp + 24 + VAL_TYPE], JVT_STR
    mov rcx, [rsp + 1216]
    mov [rsp + 24 + VAL_DATA], rcx
    mov rcx, [rsp + 1224]
    mov [rsp + 24 + VAL_LEN], rcx
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_data]
    mov ecx, 4
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 1212]
    mov [rsp + 24 + VAL_DATA], rax
    mov dword [rsp + 48 + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 1208]
    mov [rsp + 48 + VAL_DATA], rax
    mov rdi, rbx
    mov rsi, rsp                ; onmessage fn
    lea rdx, [rsp + 48]         ; this = dc
    lea rcx, [rsp + 24]         ; args = [ev]
    mov r8d, 1
    lea r9, [rsp + 72]
    call js_call_val
    jmp .poll_rx_dc             ; drain any additional queued messages

.next:
    inc r12d
    jmp .loop

.done:
    mov dword [rel g_rtc_polling], 0
    add rsp, 1280
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.ret_fast:
    ret

; ============================================================================
; v0.10.0 Web Components, MSE, EventTarget, TrustedTypes, TextEncoder/Decoder,
; ResizeObserver/IntersectionObserver & structuredClone Implementation
; ============================================================================

; Internal: _es_attach_event_target(rdi=vm, esi=hobj_id)
_es_attach_event_target:
    push rbx
    push r12
    mov rbx, rdi
    mov r12d, esi
    lea rdx, [rel s_addEventListener]
    mov ecx, 16
    mov r8d, NFN_ET_ADD
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_removeEvLst]
    mov ecx, 19
    mov r8d, NFN_ET_REM
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_dispatchEvent]
    mov ecx, 13
    mov r8d, NFN_ET_DISP
    call es_set_nfn_prop
    pop r12
    pop rbx
    ret

; Internal: _es_et_dispatch_ev(rdi=vm, esi=hobj_id, rdx=type_ptr, rcx=type_len, r8=ev_val_ptr)
; Invokes all matching listeners in hobj.__et AND hobj["on" + type] if set!
_es_et_dispatch_ev:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp+0..23]=tmp1, [rsp+24..47]=tmp2, [rsp+48..71]=this_val, [rsp+72..95]=ret_val
    ; [rsp+96]=arr_id, [rsp+100]=arr_len, [rsp+104]=ev_val_ptr, [rsp+112]=tp, [rsp+120]=tl
    ; [rsp+128..191]=on_buf[64]
    sub rsp, 200
    mov rbx, rdi
    mov r12d, esi               ; hobj_id
    mov r13, rdx                ; type_ptr
    mov r14, rcx                ; type_len
    mov [rsp + 104], r8
    mov [rsp + 112], rdx
    mov [rsp + 120], rcx

    mov dword [rsp + 48 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 48 + VAL_DATA], r12
    mov qword [rsp + 48 + VAL_LEN], 0

    ; 1. Check inline property "on<type>" on hobj
    cmp r14, 58
    ja .chk_arr
    mov byte [rsp + 128], 'o'
    mov byte [rsp + 129], 'n'
    lea rdi, [rsp + 130]
    mov rsi, r13
    mov rdx, r14
    call mem_copy
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rsp + 128]
    lea rcx, [r14 + 2]
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .chk_arr
    mov eax, [rsp + VAL_TYPE]
    cmp eax, JVT_FN
    je .call_on
    cmp eax, JVT_NATIVE_FN
    jne .chk_arr
.call_on:
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 48]
    mov rcx, [rsp + 104]
    mov r8d, 1
    lea r9, [rsp + 72]
    call js_call_val

.chk_arr:
    ; 2. Walk hobj.__et alternating [type_str, fn_val, ...]
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel sv10_et]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .done
    cmp dword [rsp + VAL_TYPE], JVT_ARR
    jne .done
    mov eax, [rsp + VAL_DATA]
    cmp eax, [rbx + VM_ARRS_CAP]
    jae .done
    mov [rsp + 96], eax
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov eax, [r11 +  rax + HARR_LEN]
    pop r11
    mov [rsp + 100], eax
    xor r15d, r15d
.lp:
    lea eax, [r15d + 1]
    cmp eax, [rsp + 100]
    jae .done
    mov rdi, rbx
    mov esi, [rsp + 96]
    mov edx, r15d
    mov rcx, rsp
    call vm_harr_get
    cmp dword [rsp + VAL_TYPE], JVT_STR
    jne .nxt
    mov rdi, [rsp + VAL_DATA]
    mov rsi, [rsp + VAL_LEN]
    mov rdx, [rsp + 112]
    mov rcx, [rsp + 120]
    call str_eq
    test eax, eax
    jz .nxt
    mov rdi, rbx
    mov esi, [rsp + 96]
    lea edx, [r15d + 1]
    lea rcx, [rsp + 24]
    call vm_harr_get
    mov rdi, rbx
    lea rsi, [rsp + 24]
    lea rdx, [rsp + 48]
    mov rcx, [rsp + 104]
    mov r8d, 1
    lea r9, [rsp + 72]
    call js_call_val
.nxt:
    add r15d, 2
    jmp .lp

.done:
    add rsp, 200
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; Internal: _es_et_dispatch_type(rdi=vm, esi=hobj_id, rdx=type_ptr, ecx=type_len)
; Builds a simple { type: type_str, target: hobj } event and dispatches it!
_es_et_dispatch_type:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 56                 ; [rsp..23]=tmp, [rsp+24..47]=ev_val
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov r14d, ecx
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 24 + VAL_DATA], rax
    mov qword [rsp + 24 + VAL_LEN], 0
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], r13
    mov [rsp + VAL_LEN], r14
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_type]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r12d
    mov rdx, r13
    mov rcx, r14
    lea r8, [rsp + 24]
    call _es_et_dispatch_ev
.done:
    add rsp, 56
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Internal: _es_structured_clone(rdi=vm, rsi=in_val, rdx=out_val, ecx=depth)
_es_structured_clone:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56                 ; [rsp..23]=elem_in, [rsp+24..47]=elem_out, [rsp+48]=depth
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov [rsp + 48], ecx

    ; Default: shallow copy (exact for primitives, strings, functions, null/undef/bool/int/float)
    mov rdi, r13
    mov rsi, r12
    call val_copy
    cmp dword [rsp + 48], 16
    jae .done

    mov eax, [r12 + VAL_TYPE]
    cmp eax, JVT_BYTES
    je .cl_bytes
    cmp eax, JVT_ARR
    je .cl_arr
    cmp eax, JVT_HOBJ
    je .cl_hobj
    jmp .done

.cl_bytes:
    mov r14, [r12 + VAL_LEN]
    test r14, r14
    jz .done
    mov rdi, rbx
    mov rsi, r14
    call vm_arena_alloc
    test rax, rax
    jz .done
    mov r15, rax
    mov rdi, r15
    mov rsi, [r12 + VAL_DATA]
    mov rdx, r14
    call mem_copy
    mov [r13 + VAL_DATA], r15
    jmp .done

.cl_arr:
    mov r14d, [r12 + VAL_DATA]
    cmp r14d, [rbx + VM_ARRS_CAP]
    jae .done
    mov rax, r14
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r15d, [r11 +  rax + HARR_LEN]
    pop r11
    mov rdi, rbx
    mov esi, r15d
    cmp esi, 4
    jae .ca_new
    mov esi, 4
.ca_new:
    call vm_harr_new
    test eax, eax
    js .done
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    mov [rsp + 52], eax         ; dst_arr
    xor ecx, ecx
.ca_l:
    cmp ecx, r15d
    jae .done
    push rcx
    mov rdi, rbx
    mov esi, r14d
    mov edx, ecx
    lea rcx, [rsp + 8]
    call vm_harr_get
    mov rdi, rbx
    lea rsi, [rsp + 8]
    lea rdx, [rsp + 8 + 24]
    mov ecx, [rsp + 8 + 48]
    inc ecx
    call _es_structured_clone
    mov rdi, rbx
    mov esi, [rsp + 8 + 52]
    lea rdx, [rsp + 8 + 24]
    call vm_harr_push
    pop rcx
    inc ecx
    jmp .ca_l

.cl_hobj:
    mov r14d, [r12 + VAL_DATA]
    cmp r14d, VM_MAX_OBJS
    jae .done
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    mov [rsp + 52], eax         ; dst_obj
    imul rax, r14, HOBJ_SIZE
    lea r14, [rbx + VM_OBJS_OFF + rax]
    mov r15d, [r14 + HOBJ_PROP_COUNT]
    xor ecx, ecx
.co_l:
    cmp ecx, r15d
    jae .done
    push rcx
    imul rax, rcx, PROP_SIZE
    mov r8, [r14 + HOBJ_PROPS_PTR]
    add r8, rax
    push r8
    mov rdi, rbx
    lea rsi, [r8 + PROP_VAL]
    lea rdx, [rsp + 16 + 24]
    mov ecx, [rsp + 16 + 48]
    inc ecx
    call _es_structured_clone
    pop r8
    mov rdi, rbx
    mov esi, [rsp + 8 + 52]
    mov rdx, [r8 + PROP_KEY_PTR]
    mov rcx, [r8 + PROP_KEY_LEN]
    lea r8, [rsp + 8 + 24]
    call vm_hobj_set
    pop rcx
    inc ecx
    jmp .co_l

.done:
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; es_exec_v10_nfn(rdi=vm, esi=nfn_id, rdx=this_val, rcx=args, r8d=argc, r9=out_val)
; Handles TextEncoder/Decoder, EventTarget, MediaSource/SourceBuffer,
; TrustedTypes policy, ResizeObserver/IntersectionObserver!
; ============================================================================
es_exec_v10_nfn:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=tmp1, [rsp+24..47]=tmp2, [rsp+48]=p1, [rsp+56]=l1, [rsp+64]=args, [rsp+72]=argc
    sub rsp, 88
    mov rbx, rdi
    mov r14d, esi               ; nfn_id
    mov r12, rdx                ; this_val
    mov [rsp + 64], rcx         ; args
    mov [rsp + 72], r8          ; argc
    mov r13, r9                 ; out_val

    cmp r14d, NFN_TEXTENC_ENCODE
    je .v10_encode
    cmp r14d, NFN_TEXTDEC_DECODE
    je .v10_decode
    cmp r14d, NFN_ET_ADD
    je .v10_et_add
    cmp r14d, NFN_ET_REM
    je .v10_et_rem
    cmp r14d, NFN_ET_DISP
    je .v10_et_disp
    cmp r14d, NFN_MSE_ADDSB
    je .v10_mse_addsb
    cmp r14d, NFN_MSE_END
    je .v10_mse_end
    cmp r14d, NFN_SB_APPEND
    je .v10_sb_append
    cmp r14d, NFN_TT_HTML
    je .v10_tt_call
    cmp r14d, NFN_TT_SCRIPT
    je .v10_tt_call
    cmp r14d, NFN_TT_URL
    je .v10_tt_call
    cmp r14d, NFN_OBS_OBSERVE
    je .v10_obs_observe
    cmp r14d, NFN_EMPTY_ARR
    je .v10_empty_arr
    cmp r14d, NFN_NUM_ISFINITE
    je .v10_num_isfin
    cmp r14d, NFN_NUM_ISNAN
    je .v10_num_isnan
    cmp r14d, NFN_NUM_ISINT
    je .v10_num_isint
    cmp r14d, NFN_NUM_ISSAFEINT
    je .v10_num_issafe
    cmp r14d, NFN_MATH_TRUNC
    je .v10_math_trunc
    cmp r14d, NFN_BIGINT_ASUINT
    je .v10_bi_asuint
    cmp r14d, NFN_ARR_ITER
    je .v10_arr_iter
    cmp r14d, NFN_ITER_NEXT
    je .v10_iter_next
    cmp r14d, NFN_ITER_SELF
    je .v10_iter_self
    cmp r14d, NFN_OBJ_DEFPROPS
    je .v10_obj_defprops
    jmp .done

.v10_obj_defprops:
    ; Object.defineProperties(obj, props)
    cmp qword [rsp + 72], 2
    jb .done
    mov rcx, [rsp + 64]
    mov rdi, r13
    mov rsi, rcx
    call val_copy
    mov rcx, [rsp + 64]
    cmp dword [rcx + VAL_SIZE + VAL_TYPE], JVT_HOBJ
    jne .done
    mov eax, [rcx + VAL_TYPE]
    cmp eax, JVT_HOBJ
    je .v10_odp_hobj
    cmp eax, JVT_FN
    je .v10_odp_fn
    cmp eax, JVT_NODE
    je .v10_odp_node
    cmp eax, JVT_OBJ
    je .v10_odp_bobj
    jmp .done
.v10_odp_fn:
    mov rdi, rbx
    mov esi, [rcx + VAL_DATA]
    call vm_get_fn_obj
    mov r14d, eax
    jmp .v10_odp_have_tgt
.v10_odp_node:
    mov rdi, rbx
    mov esi, [rcx + VAL_DATA]
    call vm_get_node_expando
    mov r14d, eax
    jmp .v10_odp_have_tgt
.v10_odp_bobj:
    mov rdi, rbx
    mov esi, [rcx + VAL_DATA]
    call vm_get_builtin_expando
    test eax, eax
    js .done
    mov r14d, eax
    jmp .v10_odp_have_tgt
.v10_odp_hobj:
    mov r14d, [rcx + VAL_DATA]  ; target obj_id
.v10_odp_have_tgt:
    test r14d, r14d
    js .done
    mov rcx, [rsp + 64]
    mov eax, [rcx + VAL_SIZE + VAL_DATA] ; props obj_id
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rdx, rax, HOBJ_SIZE
    lea r15, [rbx + VM_OBJS_OFF + rdx]
    xor ecx, ecx
.v10_odp_l:
    cmp ecx, [r15 + HOBJ_PROP_COUNT]
    jae .done
    push rcx
    mov rax, [r15 + HOBJ_PROPS_PTR]
    imul rdx, rcx, PROP_SIZE
    mov r8, [rax + rdx + PROP_KEY_PTR]
    mov r9, [rax + rdx + PROP_KEY_LEN]
    cmp dword [rax + rdx + PROP_VAL + VAL_TYPE], JVT_HOBJ
    jne .v10_odp_n
    mov esi, [rax + rdx + PROP_VAL + VAL_DATA] ; desc obj_id
    push r8
    push r9
    push rsi
    mov rdi, rbx
    lea rdx, [rel s_value]
    mov ecx, 5
    lea r8, [rsp + 32]          ; [rsp+32] -> outer [rsp] (tmp1)
    call vm_hobj_get_raw
    pop rsi
    pop r9
    pop r8
    test eax, eax
    jz .v10_odp_gs
    mov rdi, rbx
    mov esi, r14d
    mov rdx, r8
    mov rcx, r9
    lea r8, [rsp + 8]           ; outer [rsp] (tmp1)
    call vm_hobj_define
    jmp .v10_odp_n
.v10_odp_gs:
    ; Check get/set accessor in descriptor
    push r8
    push r9
    push rsi
    mov dword [rsp + 32 + VAL_TYPE], JVT_ACCESSOR
    mov dword [rsp + 32 + VAL_DATA], -1
    mov dword [rsp + 32 + VAL_DATA + 4], -1
    mov qword [rsp + 32 + VAL_LEN], 0
    mov dword [rsp + 32 + 48], 0 ; has_acc = 0
    mov rdi, rbx
    lea rdx, [rel s_get]
    mov ecx, 3
    lea r8, [rsp + 32 + 24]     ; tmp2
    call vm_hobj_get_raw
    test eax, eax
    jz .v10_odp_s
    cmp dword [rsp + 32 + 24 + VAL_TYPE], JVT_FN
    je .v10_odp_gfn
    cmp dword [rsp + 32 + 24 + VAL_TYPE], JVT_NATIVE_FN
    jne .v10_odp_s
    mov eax, [rsp + 32 + 24 + VAL_DATA]
    or eax, ACC_NATIVE_BIT
    jmp .v10_odp_gst
.v10_odp_gfn:
    mov eax, [rsp + 32 + 24 + VAL_DATA]
.v10_odp_gst:
    mov [rsp + 32 + VAL_DATA], eax
    mov dword [rsp + 32 + 48], 1
.v10_odp_s:
    mov rdi, rbx
    mov esi, [rsp]
    lea rdx, [rel s_set]
    mov ecx, 3
    lea r8, [rsp + 32 + 24]
    call vm_hobj_get_raw
    test eax, eax
    jz .v10_odp_acc_wr
    cmp dword [rsp + 32 + 24 + VAL_TYPE], JVT_FN
    je .v10_odp_sfn
    cmp dword [rsp + 32 + 24 + VAL_TYPE], JVT_NATIVE_FN
    jne .v10_odp_acc_wr
    mov eax, [rsp + 32 + 24 + VAL_DATA]
    or eax, ACC_NATIVE_BIT
    jmp .v10_odp_sst
.v10_odp_sfn:
    mov eax, [rsp + 32 + 24 + VAL_DATA]
.v10_odp_sst:
    mov [rsp + 32 + VAL_DATA + 4], eax
    mov dword [rsp + 32 + 48], 1
.v10_odp_acc_wr:
    cmp dword [rsp + 32 + 48], 0
    jne .v10_odp_do_def
    lea rdi, [rsp + 32]
    call val_set_null
.v10_odp_do_def:
    pop rsi
    pop r9
    pop r8
    mov rdi, rbx
    mov esi, r14d
    mov rdx, r8
    mov rcx, r9
    lea r8, [rsp + 8]
    call vm_hobj_define
.v10_odp_n:
    pop rcx
    inc ecx
    jmp .v10_odp_l

.v10_iter_self:
    test r12, r12
    jz .done
    mov rdi, r13
    mov rsi, r12
    call val_copy
    jmp .done

.v10_arr_iter:
    ; Create real ES6 iterator { next(), [Symbol.iterator]() } over Array / String / Set / Map
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r15d, eax
    imul rcx, r15, HOBJ_SIZE
    mov qword [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], -1
    mov qword [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], 0
    test r12, r12
    jz .v10_ai_bind
    mov eax, [r12 + VAL_TYPE]
    cmp eax, JVT_ARR
    jne .v10_ai_chk_str
    mov rax, [r12 + VAL_DATA]
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rax ; arr_id
    jmp .v10_ai_bind
.v10_ai_chk_str:
    cmp eax, JVT_STR
    jne .v10_ai_chk_hobj
    ; Materialize chars into small array so iterator handles strings cleanly
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .v10_ai_bind
    push rax
    mov r14, [r12 + VAL_LEN]
    xor ecx, ecx
.v10_ais_l:
    cmp rcx, r14
    jae .v10_ais_d
    push rcx
    mov rax, [r12 + VAL_DATA]
    add rax, rcx
    mov dword [rsp + 16 + VAL_TYPE], JVT_STR
    mov [rsp + 16 + VAL_DATA], rax
    mov qword [rsp + 16 + VAL_LEN], 1
    mov rdi, rbx
    mov esi, [rsp + 8]
    lea rdx, [rsp + 16]
    call vm_harr_push
    pop rcx
    inc rcx
    jmp .v10_ais_l
.v10_ais_d:
    pop rax
    imul rcx, r15, HOBJ_SIZE
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rax
    jmp .v10_ai_bind
.v10_ai_chk_hobj:
    cmp eax, JVT_HOBJ
    jne .v10_ai_bind
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .v10_ai_bind
    imul rdx, rax, HOBJ_SIZE
    test dword [rbx + VM_OBJS_OFF + rdx + HOBJ_FLAGS], OBJF_SET
    jz .v10_ai_bind
    mov rax, [rbx + VM_OBJS_OFF + rdx + HOBJ_EXTRA]
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rax
.v10_ai_bind:
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_next]
    mov ecx, 4
    mov r8d, NFN_ITER_NEXT
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_sym_iter_key]
    mov ecx, 23
    mov r8d, NFN_ITER_SELF
    call es_set_nfn_prop
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r15
    mov qword [r13 + VAL_LEN], 0
    jmp .done

.v10_iter_next:
    ; Return { value, done }
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r15d, eax               ; res_obj
    mov rdi, rsp
    call val_set_null           ; [rsp] = value (default undefined)
    mov qword [rsp + 48], 1     ; done = true
    test r12, r12
    jz .v10_in_set
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .v10_in_set
    mov eax, [r12 + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .v10_in_set
    imul rcx, rax, HOBJ_SIZE
    mov rdx, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA]  ; arr_id
    mov r8, [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2]  ; idx
    test rdx, rdx
    js .v10_in_set
    cmp edx, [rbx + VM_ARRS_CAP]
    jae .v10_in_set
    mov r9, rdx
    shl r9, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    cmp r8d, [r11 +  r9 + HARR_LEN]
    pop r11
    jae .v10_in_set
    inc qword [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2]
    mov qword [rsp + 48], 0     ; done = false
    mov rdi, rbx
    mov esi, edx
    mov edx, r8d
    mov rcx, rsp
    call vm_harr_get
.v10_in_set:
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_value]
    mov ecx, 5
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + 24 + VAL_TYPE], JVT_BOOL
    mov rax, [rsp + 48]
    mov [rsp + 24 + VAL_DATA], rax
    mov qword [rsp + 24 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_done]
    mov ecx, 4
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r15
    mov qword [r13 + VAL_LEN], 0
    jmp .done

.v10_num_isfin:
    xor eax, eax
    cmp qword [rsp + 72], 1
    jb .v10_ret_b
    mov rcx, [rsp + 64]
    cmp dword [rcx + VAL_TYPE], JVT_INT
    je .v10_ret_b1
    cmp dword [rcx + VAL_TYPE], JVT_FLOAT
    jne .v10_ret_b
    mov rdx, [rcx + VAL_DATA]
    mov r8, 0x7FF0000000000000
    and rdx, r8
    cmp rdx, r8
    setne al
    movzx eax, al
    jmp .v10_ret_b
.v10_num_isnan:
    xor eax, eax
    cmp qword [rsp + 72], 1
    jb .v10_ret_b
    mov rcx, [rsp + 64]
    cmp dword [rcx + VAL_TYPE], JVT_FLOAT
    jne .v10_ret_b
    movsd xmm0, [rcx + VAL_DATA]
    ucomisd xmm0, xmm0
    setp al
    movzx eax, al
    jmp .v10_ret_b
.v10_num_isint:
    xor eax, eax
    cmp qword [rsp + 72], 1
    jb .v10_ret_b
    mov rcx, [rsp + 64]
    cmp dword [rcx + VAL_TYPE], JVT_INT
    je .v10_ret_b1
    cmp dword [rcx + VAL_TYPE], JVT_FLOAT
    jne .v10_ret_b
    movsd xmm0, [rcx + VAL_DATA]
    ucomisd xmm0, xmm0
    jp .v10_ret_b
    cvttsd2si rdx, xmm0
    cvtsi2sd xmm1, rdx
    ucomisd xmm0, xmm1
    sete al
    movzx eax, al
    jmp .v10_ret_b
.v10_num_issafe:
    xor eax, eax
    cmp qword [rsp + 72], 1
    jb .v10_ret_b
    mov rcx, [rsp + 64]
    cmp dword [rcx + VAL_TYPE], JVT_INT
    jne .v10_ns_f
    mov rdx, [rcx + VAL_DATA]
    jmp .v10_ns_r
.v10_ns_f:
    cmp dword [rcx + VAL_TYPE], JVT_FLOAT
    jne .v10_ret_b
    movsd xmm0, [rcx + VAL_DATA]
    ucomisd xmm0, xmm0
    jp .v10_ret_b
    cvttsd2si rdx, xmm0
    cvtsi2sd xmm1, rdx
    ucomisd xmm0, xmm1
    jne .v10_ret_b
.v10_ns_r:
    mov r8, 9007199254740991
    cmp rdx, r8
    jg .v10_ret_b
    neg r8
    cmp rdx, r8
    jl .v10_ret_b
.v10_ret_b1:
    mov eax, 1
.v10_ret_b:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
    jmp .done
.v10_math_trunc:
    xor eax, eax
    cmp qword [rsp + 72], 1
    jb .v10_mt_s
    mov rdi, [rsp + 64]
    call val_to_f64
    cvttsd2si rax, xmm0
.v10_mt_s:
    mov dword [r13 + VAL_TYPE], JVT_INT
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
    jmp .done
.v10_bi_asuint:
    xor eax, eax
    cmp qword [rsp + 72], 2
    jb .v10_bi_s
    mov rdi, [rsp + 64]
    call val_to_int
    mov ecx, eax
    mov rdi, [rsp + 64]
    add rdi, VAL_SIZE
    call val_to_int
    cmp ecx, 64
    jae .v10_bi_s
    mov rdx, 1
    shl rdx, cl
    dec rdx
    and rax, rdx
.v10_bi_s:
    mov dword [r13 + VAL_TYPE], JVT_BIGINT
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
    jmp .done

; --- TextEncoder.encode(str) -> Uint8Array (JVT_BYTES) ---
.v10_encode:
    xor r15d, r15d
    cmp qword [rsp + 72], 1
    jb .enc_empty
    mov rdi, rbx
    mov rsi, [rsp + 64]
    lea rdx, [rsp + 48]
    lea rcx, [rsp + 56]
    call val_to_str
    mov r15, [rsp + 56]
    test r15, r15
    jz .enc_empty
    mov rdi, rbx
    mov rsi, r15
    call vm_arena_alloc
    test rax, rax
    jz .done
    push rax
    mov rdi, rax
    mov rsi, [rsp + 8 + 48]
    mov rdx, r15
    call mem_copy
    pop rax
    mov dword [r13 + VAL_TYPE], JVT_BYTES
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r15
    jmp .done
.enc_empty:
    mov dword [r13 + VAL_TYPE], JVT_BYTES
    lea rax, [rel s_empty]
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
    jmp .done

; --- TextDecoder.decode(buf) -> string ---
.v10_decode:
    mov dword [r13 + VAL_TYPE], JVT_STR
    lea rax, [rel s_empty]
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
    cmp qword [rsp + 72], 1
    jb .done
    mov rsi, [rsp + 64]
    mov eax, [rsi + VAL_TYPE]
    cmp eax, JVT_BYTES
    je .dec_raw
    cmp eax, JVT_STR
    je .dec_raw
    cmp eax, JVT_HOBJ
    jne .done
    mov eax, [rsi + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rax, HOBJ_SIZE
    mov rdx, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA]
    mov rcx, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA2]
    jmp .dec_copy
.dec_raw:
    mov rdx, [rsi + VAL_DATA]
    mov rcx, [rsi + VAL_LEN]
.dec_copy:
    test rdx, rdx
    jz .done
    test rcx, rcx
    jz .done
    mov r15, rcx
    mov rdi, rbx
    mov rsi, rdx
    mov rdx, r15
    call vm_arena_strdup
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], r15
    jmp .done

; --- EventTarget.addEventListener(type, fn) ---
.v10_et_add:
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    cmp qword [rsp + 72], 2
    jb .done
    mov r14d, [r12 + VAL_DATA]
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_et]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .eta_new
    cmp dword [rsp + VAL_TYPE], JVT_ARR
    je .eta_have
.eta_new:
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    mov dword [rsp + VAL_TYPE], JVT_ARR
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_et]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
.eta_have:
    mov r15d, [rsp + VAL_DATA]  ; arr_id
    mov rdi, rbx
    mov rsi, [rsp + 64]
    lea rdx, [rsp + 48]
    lea rcx, [rsp + 56]
    call val_to_str
    mov dword [rsp + 24 + VAL_TYPE], JVT_STR
    mov rax, [rsp + 48]
    mov [rsp + 24 + VAL_DATA], rax
    mov rax, [rsp + 56]
    mov [rsp + 24 + VAL_LEN], rax
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rsp + 24]
    call vm_harr_push
    mov rdi, rbx
    mov esi, r15d
    mov rdx, [rsp + 64]
    add rdx, VAL_SIZE
    call vm_harr_push
    jmp .done

; --- EventTarget.removeEventListener(type, fn) ---
.v10_et_rem:
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    cmp qword [rsp + 72], 2
    jb .done
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel sv10_et]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .done
    cmp dword [rsp + VAL_TYPE], JVT_ARR
    jne .done
    mov r14d, [rsp + VAL_DATA]
    mov rdi, rbx
    mov rsi, [rsp + 64]
    lea rdx, [rsp + 48]
    lea rcx, [rsp + 56]
    call val_to_str
    mov rax, r14
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r15d, [r11 +  rax + HARR_LEN]
    pop r11
    xor ecx, ecx
.etr_l:
    lea eax, [ecx + 1]
    cmp eax, r15d
    jae .done
    push rcx
    mov rdi, rbx
    mov esi, r14d
    mov edx, ecx
    lea rcx, [rsp + 8]
    call vm_harr_get
    cmp dword [rsp + 8 + VAL_TYPE], JVT_STR
    jne .etr_n
    mov rdi, [rsp + 8 + VAL_DATA]
    mov rsi, [rsp + 8 + VAL_LEN]
    mov rdx, [rsp + 8 + 48]
    mov rcx, [rsp + 8 + 56]
    call str_eq
    test eax, eax
    jz .etr_n
    mov rdi, rbx
    mov esi, r14d
    mov edx, [rsp]
    inc edx
    lea rcx, [rsp + 8 + 24]
    call vm_harr_get
    mov r8, [rsp + 8 + 64]
    add r8, VAL_SIZE
    mov rax, [rsp + 8 + 24 + VAL_DATA]
    cmp rax, [r8 + VAL_DATA]
    jne .etr_n
    ; Clear matched slot by setting type to null
    lea rdi, [rsp + 8]
    call val_set_null
    mov rdi, rbx
    mov esi, r14d
    mov edx, [rsp]
    lea rcx, [rsp + 8]
    call vm_harr_set
.etr_n:
    pop rcx
    add ecx, 2
    jmp .etr_l

; --- EventTarget.dispatchEvent(ev) ---
.v10_et_disp:
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov qword [r13 + VAL_DATA], 1
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    cmp qword [rsp + 72], 1
    jb .done
    mov rsi, [rsp + 64]
    cmp dword [rsi + VAL_TYPE], JVT_HOBJ
    jne .etd_str
    mov rdi, rbx
    mov esi, [rsi + VAL_DATA]
    lea rdx, [rel s_type]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .done
    mov rdi, rbx
    mov rsi, rsp
    lea rdx, [rsp + 48]
    lea rcx, [rsp + 56]
    call val_to_str
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    mov rdx, [rsp + 48]
    mov rcx, [rsp + 56]
    mov r8, [rsp + 64]
    call _es_et_dispatch_ev
    jmp .done
.etd_str:
    mov rdi, rbx
    lea rdx, [rsp + 48]
    lea rcx, [rsp + 56]
    call val_to_str
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    mov rdx, [rsp + 48]
    mov ecx, [rsp + 56]
    call _es_et_dispatch_type
    jmp .done

; --- MediaSource.addSourceBuffer(mime) -> SourceBuffer HOBJ ---
.v10_mse_addsb:
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov r14d, [r12 + VAL_DATA]  ; ms_hobj_id
    ; Get mse_id
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_mse_id]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_get
    mov rdi, rsp
    call val_to_int
    mov [rsp + 48], rax         ; mse_id
    ; Detect if mime starts with "audio/"
    mov qword [rsp + 56], 0
    cmp qword [rsp + 72], 1
    jb .sb_mk
    mov rdi, rbx
    mov rsi, [rsp + 64]
    lea rdx, [rsp + 24]
    lea rcx, [rsp + 32]
    call val_to_str
    cmp qword [rsp + 32], 6
    jb .sb_mk
    mov rdi, [rsp + 24]
    lea rsi, [rel sv10_audio_pfx]
    mov edx, 6
    call str_casecmp
    test rax, rax
    jnz .sb_mk
    mov qword [rsp + 56], 1     ; is_audio = 1
.sb_mk:
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r15d, eax               ; sb_hobj_id
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov rax, [rsp + 48]
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel sv10_mse_id]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov rax, [rsp + 56]
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel sv10_is_audio]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov qword [rsp + VAL_DATA], 0
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel sv10_updating]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel sv10_appendBuffer]
    mov ecx, 12
    mov r8d, NFN_SB_APPEND
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_abort]
    mov ecx, 5
    mov r8d, NFN_NOOP
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel s_remove]
    mov ecx, 6
    mov r8d, NFN_NOOP
    call es_set_nfn_prop
    mov rdi, rbx
    mov esi, r15d
    call _es_attach_event_target
    ; Push sb onto ms.sourceBuffers
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_sourceBuffers]
    mov ecx, 13
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .sb_ret
    cmp dword [rsp + VAL_TYPE], JVT_ARR
    jne .sb_ret
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 24 + VAL_DATA], r15
    mov rdi, rbx
    mov esi, [rsp + VAL_DATA]
    lea rdx, [rsp + 24]
    call vm_harr_push
.sb_ret:
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r15
    jmp .done

; --- MediaSource.endOfStream() ---
.v10_mse_end:
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel sv10_ended]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 5
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel sv10_readyState]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_set
    jmp .done

; --- SourceBuffer.appendBuffer(uint8ArrayOrArrayBuffer) ---
.v10_sb_append:
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    cmp qword [rsp + 72], 1
    jb .done
    mov r14d, [r12 + VAL_DATA]  ; sb_hobj_id
    ; Extract (data_ptr, data_len) from JVT_BYTES or OBJF_ARRAYBUF HOBJ
    mov rsi, [rsp + 64]
    mov eax, [rsi + VAL_TYPE]
    cmp eax, JVT_BYTES
    je .sba_bytes
    cmp eax, JVT_STR
    je .sba_bytes
    cmp eax, JVT_HOBJ
    jne .done
    mov eax, [rsi + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rax, HOBJ_SIZE
    mov rdx, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA]
    mov rcx, [rbx + VM_OBJS_OFF + rax + HOBJ_EXTRA2]
    jmp .sba_got
.sba_bytes:
    mov rdx, [rsi + VAL_DATA]
    mov rcx, [rsi + VAL_LEN]
.sba_got:
    mov [rsp + 48], rdx         ; data_ptr
    mov [rsp + 56], rcx         ; data_len
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_mse_id]
    mov ecx, 8
    mov r8, rsp
    call vm_hobj_get
    mov rdi, rsp
    call val_to_int
    mov r15d, eax               ; mse_id
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_is_audio]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_get
    mov rdi, rsp
    call val_to_int
    mov ecx, eax                ; is_audio
    mov edi, r15d
    mov rsi, [rsp + 48]
    mov rdx, [rsp + 56]
    call mse_append_buffer
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    ; Fire "updateend" event on SourceBuffer!
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_updateend]
    mov ecx, 9
    call _es_et_dispatch_type
    jmp .done

; --- TrustedTypePolicy.{createHTML, createScript, createScriptURL} ---
.v10_tt_call:
    ; Select rule callback name by nfn_id
    lea r15, [rel sv10_createHTML]
    mov ecx, 10
    cmp r14d, NFN_TT_SCRIPT
    jne .ttc_chk_u
    lea r15, [rel sv10_createScript]
    mov ecx, 12
    jmp .ttc_go
.ttc_chk_u:
    cmp r14d, NFN_TT_URL
    jne .ttc_go
    lea r15, [rel sv10_createScrURL]
    mov ecx, 15
.ttc_go:
    mov [rsp + 56], rcx         ; cb_name_len
    test r12, r12
    jz .ttc_pass
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .ttc_pass
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel sv10_rules]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .ttc_pass
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    jne .ttc_pass
    mov rdi, rbx
    mov esi, [rsp + VAL_DATA]
    mov rdx, r15
    mov rcx, [rsp + 56]
    lea r8, [rsp + 24]
    call vm_hobj_get
    test eax, eax
    jz .ttc_pass
    mov eax, [rsp + 24 + VAL_TYPE]
    cmp eax, JVT_FN
    je .ttc_invoke
    cmp eax, JVT_NATIVE_FN
    jne .ttc_pass
.ttc_invoke:
    mov rdi, rbx
    lea rsi, [rsp + 24]
    mov rdx, rsp                ; this = rules
    mov rcx, [rsp + 64]
    mov r8d, [rsp + 72]
    mov r9, r13
    call js_call_val
    jmp .done
.ttc_pass:
    ; Passthrough String(arg0)
    cmp qword [rsp + 72], 1
    jb .done
    mov rdi, rbx
    mov rsi, [rsp + 64]
    lea rdx, [rsp + 48]
    lea rcx, [rsp + 56]
    call val_to_str
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov rax, [rsp + 48]
    mov [r13 + VAL_DATA], rax
    mov rax, [rsp + 56]
    mov [r13 + VAL_LEN], rax
    jmp .done

; --- ResizeObserver / IntersectionObserver .observe(target) ---
.v10_obs_observe:
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    ; Deduplicate observed targets per observer (W3C ResizeObserver/IntersectionObserver spec!)
    cmp qword [rsp + 72], 1
    jb .obs_get_cb
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel sv10_tg]
    mov ecx, 4
    lea r8, [rsp + 24]
    call vm_hobj_get_raw
    test eax, eax
    jnz .obs_have_tg
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .obs_get_cb
    mov dword [rsp + 24 + VAL_TYPE], JVT_ARR
    mov [rsp + 24 + VAL_DATA], rax
    mov qword [rsp + 24 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel sv10_tg]
    mov ecx, 4
    lea r8, [rsp + 24]
    call vm_hobj_set
.obs_have_tg:
    cmp dword [rsp + 24 + VAL_TYPE], JVT_ARR
    jne .obs_get_cb
    mov r14d, [rsp + 24 + VAL_DATA] ; tg_arr_id
    mov r8, [rbx + VM_ARRS_PTR]
    shl r14, 5
    mov r15d, [r8 + r14 + HARR_LEN]
    mov r9, [r8 + r14 + HARR_DATA]
    mov r10, [rsp + 64]         ; target JsVal*
    mov edx, [r10 + VAL_TYPE]
    mov rcx, [r10 + VAL_DATA]
    xor eax, eax
.obs_dedup_l:
    cmp eax, r15d
    jae .obs_push_tg
    imul r11, rax, VAL_SIZE
    cmp [r9 + r11 + VAL_TYPE], edx
    jne .obs_dedup_n
    cmp [r9 + r11 + VAL_DATA], rcx
    je .done                    ; already observing this exact target -> spec no-op!
.obs_dedup_n:
    inc eax
    jmp .obs_dedup_l
.obs_push_tg:
    mov rdi, rbx
    mov esi, [rsp + 24 + VAL_DATA]
    mov rdx, [rsp + 64]
    call vm_harr_push
.obs_get_cb:
    mov rdi, rbx
    mov esi, [r12 + VAL_DATA]
    lea rdx, [rel sv10_cb]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .done
    cmp dword [rsp + VAL_TYPE], JVT_FN
    jne .done
    ; Build entry { target, contentRect: { width:1280, height:720, top:0, left:0, right:1280, bottom:720 }, isIntersecting:true, intersectionRatio:1 }
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax               ; entry_id
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r15d, eax               ; rect_id
    mov dword [rsp + 24 + VAL_TYPE], JVT_INT
    mov qword [rsp + 24 + VAL_DATA], 1280
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel sv10_width]
    mov ecx, 5
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel sv10_right]
    mov ecx, 5
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov qword [rsp + 24 + VAL_DATA], 720
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel sv10_height]
    mov ecx, 6
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel sv10_bottom]
    mov ecx, 6
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov qword [rsp + 24 + VAL_DATA], 0
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel sv10_top]
    mov ecx, 3
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel sv10_left]
    mov ecx, 4
    lea r8, [rsp + 24]
    call vm_hobj_set
    ; Attach contentRect, intersectionRect, boundingClientRect, isIntersecting, intersectionRatio, target onto entry
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 24 + VAL_DATA], r15
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_contentRect]
    mov ecx, 11
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_interRect]
    mov ecx, 16
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_boundRect]
    mov ecx, 18
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov dword [rsp + 24 + VAL_TYPE], JVT_BOOL
    mov qword [rsp + 24 + VAL_DATA], 1
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_isIntersect]
    mov ecx, 14
    lea r8, [rsp + 24]
    call vm_hobj_set
    mov dword [rsp + 24 + VAL_TYPE], JVT_INT
    mov qword [rsp + 24 + VAL_DATA], 1
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_interRatio]
    mov ecx, 17
    lea r8, [rsp + 24]
    call vm_hobj_set
    cmp qword [rsp + 72], 1
    jb .obs_arr
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_target]
    mov ecx, 6
    mov r8, [rsp + 64]
    call vm_hobj_set
.obs_arr:
    mov rdi, rbx
    mov esi, 2
    call vm_harr_new
    test eax, eax
    js .done
    mov r15d, eax
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov [rsp + 24 + VAL_DATA], r14
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rsp + 24]
    call vm_harr_push
    ; Enqueue 2-arg observer microtask: cb([entry], observer)
    mov dword [rsp + 24 + VAL_TYPE], JVT_ARR
    mov [rsp + 24 + VAL_DATA], r15
    mov rdi, rbx
    mov esi, [rsp + VAL_DATA]   ; cb fn_idx
    mov edx, [r12 + VAL_DATA]   ; observer HOBJ id (2nd arg!)
    lea rcx, [rsp + 24]
    mov r8d, 0x80               ; mode 0x80 = 2-arg Observer callback
    call vm_enqueue_mt
    jmp .done

.v10_empty_arr:
    mov rdi, rbx
    mov esi, 2
    call vm_harr_new
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax

.done:
    add rsp, 88
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Custom Elements v1 Registry & Lifecycle Engine
; ============================================================================

; Internal: es_parse_iso_date(rdi=ptr, rsi=len) -> rax=epoch_ms, edx=1 ok / 0 fail
; Parses ISO-8601 date strings: YYYY-MM-DD[T| ]HH:MM:SS[.sss][Z|+HH:MM|-HH:MM]
; Uses Howard Hinnant's exact civil-from-days proleptic Gregorian formula.
es_parse_iso_date:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                 ; [rsp+0]=Y, +8=M, +16=D, +24=sec_of_day, +32=ms, +40=tz_ms
    mov r12, rdi                ; ptr
    mov r13, rsi                ; len
    xor r14, r14                ; pos = 0
    cmp r13, 10
    jb .fail
    ; Helper inline: parse 4-digit year
    xor eax, eax
    xor ecx, ecx
.py:
    movzx edx, byte [r12 + rcx]
    sub edx, '0'
    cmp edx, 9
    ja .fail
    imul eax, 10
    add eax, edx
    inc ecx
    cmp ecx, 4
    jb .py
    mov [rsp + 0], rax          ; Y
    cmp byte [r12 + 4], '-'
    jne .fail
    ; Month (2 digits)
    movzx eax, byte [r12 + 5]
    sub eax, '0'
    cmp eax, 9
    ja .fail
    movzx edx, byte [r12 + 6]
    sub edx, '0'
    cmp edx, 9
    ja .fail
    imul eax, 10
    add eax, edx
    cmp eax, 1
    jb .fail
    cmp eax, 12
    ja .fail
    mov [rsp + 8], rax          ; M
    cmp byte [r12 + 7], '-'
    jne .fail
    ; Day (2 digits)
    movzx eax, byte [r12 + 8]
    sub eax, '0'
    cmp eax, 9
    ja .fail
    movzx edx, byte [r12 + 9]
    sub edx, '0'
    cmp edx, 9
    ja .fail
    imul eax, 10
    add eax, edx
    cmp eax, 1
    jb .fail
    cmp eax, 31
    ja .fail
    mov [rsp + 16], rax         ; D
    mov qword [rsp + 24], 0     ; sec_of_day
    mov qword [rsp + 32], 0     ; ms
    mov qword [rsp + 40], 0     ; tz_offset_ms (subtracted from local time!)
    mov r14, 10
    cmp r14, r13
    jae .compute
    movzx eax, byte [r12 + r14]
    cmp al, 'T'
    je .time_start
    cmp al, 't'
    je .time_start
    cmp al, ' '
    jne .compute
.time_start:
    inc r14
    ; Need at least HH:MM (5 bytes)
    lea rax, [r14 + 5]
    cmp rax, r13
    ja .compute
    movzx eax, byte [r12 + r14]
    sub eax, '0'
    cmp eax, 9
    ja .fail
    movzx edx, byte [r12 + r14 + 1]
    sub edx, '0'
    cmp edx, 9
    ja .fail
    imul eax, 10
    add eax, edx
    imul r15, rax, 3600         ; H * 3600
    cmp byte [r12 + r14 + 2], ':'
    jne .fail
    movzx eax, byte [r12 + r14 + 3]
    sub eax, '0'
    cmp eax, 9
    ja .fail
    movzx edx, byte [r12 + r14 + 4]
    sub edx, '0'
    cmp edx, 9
    ja .fail
    imul eax, 10
    add eax, edx
    imul rax, 60
    add r15, rax                ; + M * 60
    add r14, 5
    ; Optional :SS
    lea rax, [r14 + 3]
    cmp rax, r13
    ja .save_sec
    cmp byte [r12 + r14], ':'
    jne .save_sec
    movzx eax, byte [r12 + r14 + 1]
    sub eax, '0'
    cmp eax, 9
    ja .save_sec
    movzx edx, byte [r12 + r14 + 2]
    sub edx, '0'
    cmp edx, 9
    ja .save_sec
    imul eax, 10
    add eax, edx
    add r15, rax
    add r14, 3
.save_sec:
    mov [rsp + 24], r15
    ; Optional .sss fractional seconds (up to 3 digits)
    cmp r14, r13
    jae .compute
    cmp byte [r12 + r14], '.'
    jne .chk_tz
    inc r14
    xor eax, eax
    mov ecx, 100
.pms:
    cmp r14, r13
    jae .ms_done
    movzx edx, byte [r12 + r14]
    sub edx, '0'
    cmp edx, 9
    ja .ms_done
    test ecx, ecx
    jz .pms_skip
    imul edx, ecx
    add eax, edx
    push rax
    mov eax, ecx
    xor edx, edx
    mov ebx, 10
    div ebx
    mov ecx, eax
    pop rax
.pms_skip:
    inc r14
    jmp .pms
.ms_done:
    mov [rsp + 32], rax
.chk_tz:
    cmp r14, r13
    jae .compute
    movzx eax, byte [r12 + r14]
    cmp al, 'Z'
    je .compute
    cmp al, 'z'
    je .compute
    mov ebx, 1
    cmp al, '+'
    je .tz_go
    mov ebx, -1
    cmp al, '-'
    jne .compute
.tz_go:
    inc r14
    lea rax, [r14 + 2]
    cmp rax, r13
    ja .compute
    movzx eax, byte [r12 + r14]
    sub eax, '0'
    cmp eax, 9
    ja .compute
    movzx edx, byte [r12 + r14 + 1]
    sub edx, '0'
    cmp edx, 9
    ja .compute
    imul eax, 10
    add eax, edx
    imul r15, rax, 60           ; tz_hours * 60
    add r14, 2
    cmp r14, r13
    jae .tz_mul
    cmp byte [r12 + r14], ':'
    jne .tz_mm
    inc r14
.tz_mm:
    lea rax, [r14 + 2]
    cmp rax, r13
    ja .tz_mul
    movzx eax, byte [r12 + r14]
    sub eax, '0'
    cmp eax, 9
    ja .tz_mul
    movzx edx, byte [r12 + r14 + 1]
    sub edx, '0'
    cmp edx, 9
    ja .tz_mul
    imul eax, 10
    add eax, edx
    add r15, rax                ; total tz minutes
.tz_mul:
    imul r15, 60000             ; to ms
    test ebx, ebx
    jns .tz_st
    neg r15
.tz_st:
    mov [rsp + 40], r15

.compute:
    ; Howard Hinnant days_from_civil(Y, M, D)
    mov rax, [rsp + 0]          ; Y
    mov rcx, [rsp + 8]          ; M
    cmp rcx, 2
    jg .m_gt2
    dec rax
    add rcx, 9
    jmp .m_ok
.m_gt2:
    sub rcx, 3
.m_ok:
    ; era = Y / 400 (Y >= 0), yoe = Y % 400
    xor rdx, rdx
    mov r8, 400
    div r8                      ; rax = era, rdx = yoe
    mov r9, rax                 ; era
    mov r10, rdx                ; yoe
    ; doy = (153 * m + 2) / 5 + D - 1
    imul rax, rcx, 153
    add rax, 2
    xor rdx, rdx
    mov r8, 5
    div r8
    add rax, [rsp + 16]
    dec rax                     ; doy
    ; doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
    imul rcx, r10, 365
    mov rdx, r10
    shr rdx, 2
    add rcx, rdx
    push rax
    mov rax, r10
    xor rdx, rdx
    mov r8, 100
    div r8
    sub rcx, rax
    pop rax
    add rcx, rax                ; doe
    ; days = era * 146097 + doe - 719468
    imul rax, r9, 146097
    add rax, rcx
    sub rax, 719468
    ; epoch_ms = days * 86400000 + sec_of_day * 1000 + ms - tz_offset_ms
    imul rax, 86400000
    mov rcx, [rsp + 24]
    imul rcx, 1000
    add rax, rcx
    add rax, [rsp + 32]
    sub rax, [rsp + 40]
    mov edx, 1
    jmp .ret
.fail:
    xor eax, eax
    xor edx, edx
.ret:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Internal: _es_ce_lookup(rdi=name_ptr, rsi=name_len) -> rax = CeEntry* or 0
_es_ce_lookup:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13, rsi
    mov r14d, [rel g_ce_count]
    xor ebx, ebx
.l:
    cmp ebx, r14d
    jae .miss
    imul rax, rbx, CE_ENTRY_SIZE
    lea r8, [rel g_ce_table]
    add r8, rax
    cmp dword [r8 + CE_ACTIVE], 0
    je .n
    mov rdi, [r8 + CE_NAME_PTR]
    mov esi, [r8 + CE_NAME_LEN]
    mov rdx, r12
    mov rcx, r13
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .n
    mov rax, r8
    jmp .ret
.n:
    inc ebx
    jmp .l
.miss:
    xor eax, eax
.ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Internal: _es_ce_find_for_node(rdi=vm, esi=node_idx) -> rax = CeEntry* or 0
_es_ce_find_for_node:
    cmp dword [rel g_ce_count], 0
    je .miss
    mov r8, [rdi + VM_DOC]
    test esi, esi
    js .miss
    cmp esi, [r8 + DOC_NODE_COUNT]
    jae .miss
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, esi
    shl rax, 7
    lea r8, [r9 + rax]
    cmp dword [r8 + NODE_TYPE], NODE_ELEMENT
    jne .miss
    cmp dword [r8 + NODE_TAG_ID], TAG_UNKNOWN
    jne .miss
    mov rdi, [r8 + NODE_TEXT_PTR]
    mov esi, [r8 + NODE_TEXT_LEN]
    test rdi, rdi
    jz .miss
    test esi, esi
    jle .miss
    jmp _es_ce_lookup
.miss:
    xor eax, eax
    ret

; Internal: _es_ce_upgrade_node(rdi=vm, esi=node_idx, rdx=ce_entry)
_es_ce_upgrade_node:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 88                 ; [rsp..23]=tmp, [rsp+24..47]=this_node, [rsp+48..71]=ret_val
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx

    mov rdi, rbx
    mov esi, r12d
    call vm_get_node_expando
    test eax, eax
    js .done
    mov r14d, eax               ; expando_id

    ; Already upgraded?
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_ce_up]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jnz .done

    ; Mark upgraded
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov qword [rsp + VAL_DATA], 1
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_ce_up]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_set

    ; Bind expando.__proto__ = Ctor.prototype
    mov eax, [r13 + CE_PROTO_ID]
    test eax, eax
    js .call_ctor
    mov dword [rsp + VAL_TYPE], JVT_HOBJ
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel sv10_proto_key]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set

.call_ctor:
    ; Invoke Ctor (or ES6 class __ctor__ walking __super__ chain) with this = JVT_NODE(node_idx)
    mov dword [rsp + 24 + VAL_TYPE], JVT_NODE
    mov [rsp + 24 + VAL_DATA], r12
    mov qword [rsp + 24 + VAL_LEN], 0
    mov eax, [r13 + CE_CTOR_VAL + VAL_TYPE]
    cmp eax, JVT_FN
    je .cc_fn
    cmp eax, JVT_HOBJ
    jne .done
    ; Walk class -> __super__ chain (max 32 levels) to find __ctor__!
    mov ecx, [r13 + CE_CTOR_VAL + VAL_DATA]
    xor r15d, r15d
.cc_walk:
    cmp r15d, 32
    jae .done
    inc r15d
    push rcx
    mov rdi, rbx
    mov esi, ecx
    lea rdx, [rel s_dunder_ctor_es]
    mov ecx, 8
    mov r8, rsp
    add r8, 8
    call vm_hobj_get_raw
    pop rcx
    test eax, eax
    jnz .cc_chk_fn
    push rcx
    mov rdi, rbx
    mov esi, ecx
    lea rdx, [rel s_dunder_super_es]
    mov ecx, 9
    mov r8, rsp
    add r8, 8
    call vm_hobj_get_raw
    pop rcx
    test eax, eax
    jz .done
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    jne .done
    mov ecx, [rsp + VAL_DATA]
    jmp .cc_walk
.cc_chk_fn:
    cmp dword [rsp + VAL_TYPE], JVT_FN
    jne .done
    mov rdi, rbx
    mov rsi, rsp
    jmp .cc_go
.cc_fn:
    mov rdi, rbx
    lea rsi, [r13 + CE_CTOR_VAL]
.cc_go:
    mov r15d, [rbx + VM_ERROR]
    mov dword [rbx + VM_ERROR], 0
    ; Set VM_NEW_TARGET to the derived Custom Element class for `new.target.prototype`!
    mov eax, [rbx + VM_NEW_TARGET]
    mov [rsp + 72], eax
    cmp dword [r13 + CE_CTOR_VAL + VAL_TYPE], JVT_HOBJ
    jne .cc_call_it
    mov eax, [r13 + CE_CTOR_VAL + VAL_DATA]
    mov [rbx + VM_NEW_TARGET], eax
.cc_call_it:
    lea rdx, [rsp + 24]         ; this = node
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 48]
    call js_call_val
    mov eax, [rsp + 72]
    mov [rbx + VM_NEW_TARGET], eax
    cmp dword [rel g_js_trace], 0
    je .cc_iso
    cmp dword [rbx + VM_ERROR], 0
    je .cc_iso
    mov edi, 2
    lea rsi, [rel s_tr_ce_up]
    mov edx, 11
    call sys_write_all
    mov edi, 2
    mov rsi, [r13 + CE_NAME_PTR]
    mov edx, [r13 + CE_NAME_LEN]
    call sys_write_all
    mov edi, 2
    lea rsi, [rel s_tr_ce_err]
    mov edx, 5
    call sys_write_all
    mov edi, 2
    lea rsi, [rbx + VM_ERR_MSG]
    mov edx, [rbx + VM_ERR_LEN]
    call sys_write_all
    mov edi, 2
    lea rsi, [rel s_tr_nl]
    mov edx, 1
    call sys_write_all
.cc_iso:
    mov [rbx + VM_ERROR], r15d  ; isolate upgrade errors from page script
.done:
    add rsp, 88
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; Internal: _es_ce_define(rdi=vm, rsi=name_ptr, rdx=name_len, rcx=ctor_val)
_es_ce_define:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                 ; [rsp..23]=tmp, [rsp+24]=entry_ptr
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx

    mov eax, [rel g_ce_count]
    cmp eax, CE_MAX_DEFS
    jae .done
    ; Duplicate name?
    mov rdi, r12
    mov rsi, r13
    call _es_ce_lookup
    test rax, rax
    jnz .done

    ; Duplicate lowercase name into VM arena
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call vm_arena_strdup
    test rax, rax
    jz .done
    mov r15, rax
    xor ecx, ecx
.lc:
    cmp rcx, r13
    jae .store
    movzx edx, byte [r15 + rcx]
    cmp dl, 'A'
    jb .lcn
    cmp dl, 'Z'
    ja .lcn
    or dl, 32
    mov [r15 + rcx], dl
.lcn:
    inc rcx
    jmp .lc

.store:
    mov eax, [rel g_ce_count]
    inc dword [rel g_ce_count]
    imul rax, CE_ENTRY_SIZE
    lea r8, [rel g_ce_table]
    add r8, rax
    mov [rsp + 24], r8
    mov [r8 + CE_NAME_PTR], r15
    mov [r8 + CE_NAME_LEN], r13d
    mov dword [r8 + CE_PROTO_ID], -1
    mov dword [r8 + CE_ACTIVE], 1
    lea rdi, [r8 + CE_CTOR_VAL]
    mov rsi, r14
    call val_copy

    cmp dword [rel g_js_trace], 0
    je .ce_no_tr
    mov edi, 2
    lea rsi, [rel s_tr_ce_def]
    mov edx, 15
    call sys_write_all
    mov edi, 2
    mov rsi, r15
    mov rdx, r13
    call sys_write_all
    mov edi, 2
    lea rsi, [rel s_tr_nl]
    mov edx, 1
    call sys_write_all
.ce_no_tr:

    ; Resolve Ctor.prototype HOBJ id (for both JVT_HOBJ class and JVT_FN function)
    mov eax, [r14 + VAL_TYPE]
    cmp eax, JVT_HOBJ
    je .gp_hobj
    cmp eax, JVT_FN
    jne .upgrade_all
    mov rdi, rbx
    mov esi, [r14 + VAL_DATA]
    call vm_get_fn_obj
    test eax, eax
    js .upgrade_all
    jmp .gp_lookup
.gp_hobj:
    mov eax, [r14 + VAL_DATA]
.gp_lookup:
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel s_prototype]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .upgrade_all
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    jne .upgrade_all
    mov eax, [rsp + VAL_DATA]
    mov r8, [rsp + 24]
    mov [r8 + CE_PROTO_ID], eax

.upgrade_all:
    ; Upgrade all existing matching nodes in document & fire connectedCallback!
    mov rax, [rbx + VM_DOC]
    mov r14d, [rax + DOC_NODE_COUNT]
    xor r15d, r15d
.up_l:
    cmp r15d, r14d
    jae .done
    mov rdi, rbx
    mov esi, r15d
    call _es_ce_find_for_node
    cmp rax, [rsp + 24]
    jne .up_n
    ; WHATWG HTML §4.13.4: customElements.define ONLY upgrades elements connected to Document
    ; (NEVER inert <template>.content or detached subtrees!).
    push rax
    mov rdi, [rbx + VM_DOC]
    mov esi, r15d
    call _es_node_is_connected
    mov ecx, eax
    pop rax
    test ecx, ecx
    jz .up_n
    mov rdi, rbx
    mov esi, r15d
    mov rdx, rax
    call _es_ce_upgrade_node
    mov rdi, rbx
    mov esi, r15d
    lea rdx, [rel sv10_connectedCb]
    mov ecx, 17
    call _es_ce_invoke_simple
.up_n:
    inc r15d
    jmp .up_l

.done:
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; Internal: _es_ce_invoke_simple(rdi=vm, esi=node_idx, rdx=cb_name, ecx=cb_len)
_es_ce_invoke_simple:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 80                 ; [rsp..23]=cb_val, [rsp+24..47]=this_node, [rsp+48..71]=ret_val
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov r14d, ecx
    mov rdi, rbx
    mov esi, r12d
    call vm_get_node_expando
    test eax, eax
    js .done
    mov rdi, rbx
    mov esi, eax
    mov rdx, r13
    mov rcx, r14
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .done
    cmp dword [rsp + VAL_TYPE], JVT_FN
    jne .done
    mov dword [rsp + 24 + VAL_TYPE], JVT_NODE
    mov [rsp + 24 + VAL_DATA], r12
    mov qword [rsp + 24 + VAL_LEN], 0
    mov eax, [rbx + VM_ERROR]
    push rax
    mov dword [rbx + VM_ERROR], 0
    mov rdi, rbx
    mov rsi, rsp
    add rsi, 8
    lea rdx, [rsp + 8 + 24]
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + 8 + 48]
    call js_call_val
    cmp dword [rel g_js_trace], 0
    je .is_iso
    cmp dword [rbx + VM_ERROR], 0
    je .is_iso
    mov edi, 2
    lea rsi, [rel s_tr_ce_cc]
    mov edx, 11
    call sys_write_all
    mov edi, 2
    mov rsi, r13
    mov edx, r14d
    call sys_write_all
    mov edi, 2
    lea rsi, [rel s_tr_ce_err]
    mov edx, 5
    call sys_write_all
    mov edi, 2
    lea rsi, [rbx + VM_ERR_MSG]
    mov edx, [rbx + VM_ERR_LEN]
    call sys_write_all
    mov edi, 2
    lea rsi, [rel s_tr_nl]
    mov edx, 1
    call sys_write_all
.is_iso:
    pop rax
    mov [rbx + VM_ERROR], eax
.done:
    add rsp, 80
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Exported: es_ce_upgrade_if_defined(rdi=vm, esi=node_idx)
es_ce_upgrade_if_defined:
    cmp dword [rel g_ce_count], 0
    je .ret_fast
    push rbx
    push r12
    mov rbx, rdi
    mov r12d, esi
    call _es_ce_find_for_node
    test rax, rax
    jz .done
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rax
    call _es_ce_upgrade_node
.done:
    pop r12
    pop rbx
.ret_fast:
    ret

; Internal: _es_node_is_connected(rdi=doc, esi=node_idx) -> eax = 1 if shadow-including root is Document
_es_node_is_connected:
    push rbx
    push r12
    mov rbx, rdi
    mov r12d, esi
    mov ecx, 256
.ic_lp:
    test ecx, ecx
    jz .ic_no
    dec ecx
    test r12d, r12d
    js .ic_no
    jz .ic_yes
    cmp r12d, [rbx + DOC_NODE_COUNT]
    jae .ic_no
    mov r8, [rbx + DOC_NODES_PTR]
    movsxd rdx, r12d
    shl rdx, 7
    mov eax, [r8 + rdx + NODE_TYPE]
    cmp eax, NODE_DOCUMENT
    je .ic_yes
    cmp eax, NODE_FRAGMENT
    je .ic_sr
    mov r12d, [r8 + rdx + NODE_PARENT]
    jmp .ic_lp
.ic_sr:
    push rcx
    mov rdi, rbx
    mov esi, r12d
    call dom_get_shadow_host
    pop rcx
    test eax, eax
    js .ic_no                   ; plain DocumentFragment (not shadow root) -> disconnected!
    mov r12d, eax
    jmp .ic_lp
.ic_yes:
    mov eax, 1
    pop r12
    pop rbx
    ret
.ic_no:
    xor eax, eax
    pop r12
    pop rbx
    ret

; Exported: es_ce_on_connect(rdi=vm, esi=node_idx)
es_ce_on_connect:
    cmp dword [rel g_ce_count], 0
    je .ret_fast
    cmp dword [rel g_js_timed_out], 0
    jne .ret_fast
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12d, esi
    ; WHATWG Custom Elements §4.13.5: connectedCallback fires ONLY when node is connected to Document!
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    call _es_node_is_connected
    test eax, eax
    jz .done
    mov rdi, rbx
    mov esi, r12d
    call _es_ce_find_for_node
    test rax, rax
    jz .walk_ch
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rax
    call _es_ce_upgrade_node
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel sv10_connectedCb]
    mov ecx, 17
    call _es_ce_invoke_simple
.walk_ch:
    cmp dword [rel g_js_timed_out], 0
    jne .done
    mov r8, [rbx + VM_DOC]
    cmp r12d, [r8 + DOC_NODE_COUNT]
    jae .done
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    mov r13d, [r9 + rcx + NODE_FIRST_CHILD]
.cl:
    test r13d, r13d
    js .walk_sr
    cmp dword [rel g_js_timed_out], 0
    jne .done
    ; Snapshot next_sibling BEFORE calling es_ce_on_connect(r13d) so reparenting inside connectedCallback cannot loop!
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, r13d
    shl rcx, 7
    mov r14d, [r9 + rcx + NODE_NEXT_SIBLING]
    mov rdi, rbx
    mov esi, r13d
    call es_ce_on_connect
    mov r13d, r14d
    test r13d, r13d
    js .walk_sr
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, r13d
    shl rcx, 7
    cmp [r9 + rcx + NODE_PARENT], r12d
    jne .walk_sr
    jmp .cl
.walk_sr:
    cmp dword [rel g_js_timed_out], 0
    jne .done
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    call dom_get_shadow_root
    test eax, eax
    js .done
    mov r12d, eax               ; track shadow root id for parent check
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, eax
    shl rcx, 7
    mov r13d, [r9 + rcx + NODE_FIRST_CHILD]
.sr_cl:
    test r13d, r13d
    js .done
    cmp dword [rel g_js_timed_out], 0
    jne .done
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, r13d
    shl rcx, 7
    mov r14d, [r9 + rcx + NODE_NEXT_SIBLING]
    mov rdi, rbx
    mov esi, r13d
    call es_ce_on_connect
    mov r13d, r14d
    test r13d, r13d
    js .done
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rcx, r13d
    shl rcx, 7
    cmp [r9 + rcx + NODE_PARENT], r12d
    jne .done
    jmp .sr_cl
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
.ret_fast:
    ret

; Exported: es_ce_on_disconnect(rdi=vm, esi=node_idx)
es_ce_on_disconnect:
    cmp dword [rel g_ce_count], 0
    je .ret_fast
    push rbx
    push r12
    mov rbx, rdi
    mov r12d, esi
    call _es_ce_find_for_node
    test rax, rax
    jz .done
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel sv10_disconnCb]
    mov ecx, 20
    call _es_ce_invoke_simple
.done:
    pop r12
    pop rbx
.ret_fast:
    ret

; Exported: es_ce_on_attr(rdi=vm, esi=node_idx, rdx=name_p, rcx=name_l, r8=old_p, r9=old_l, [rsp+8]=new_p, [rsp+16]=new_l)
es_ce_on_attr:
    cmp dword [rel g_ce_count], 0
    je .ret_fast
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..71]=args[3], [rsp+72..95]=cb_val, [rsp+96..119]=this_node, [rsp+120..143]=ret_val, [rsp+144..167]=obs_val
    sub rsp, 184
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx                ; name_p
    mov r14, rcx                ; name_l
    mov [rsp + 168], r8         ; old_p
    mov [rsp + 176], r9         ; old_l

    mov rdi, rbx
    mov esi, r12d
    call _es_ce_find_for_node
    test rax, rax
    jz .done
    mov r15, rax                ; CeEntry*

    ; Check static observedAttributes on Ctor (if defined as an array, require match!)
    mov eax, [r15 + CE_CTOR_VAL + VAL_TYPE]
    cmp eax, JVT_HOBJ
    je .oa_hobj
    cmp eax, JVT_FN
    jne .call_cb
    mov rdi, rbx
    mov esi, [r15 + CE_CTOR_VAL + VAL_DATA]
    call vm_get_fn_obj
    test eax, eax
    js .call_cb
    jmp .oa_get
.oa_hobj:
    mov eax, [r15 + CE_CTOR_VAL + VAL_DATA]
.oa_get:
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel sv10_obsAttrs]
    mov ecx, 18
    lea r8, [rsp + 144]
    call vm_hobj_get
    test eax, eax
    jz .call_cb
    cmp dword [rsp + 144 + VAL_TYPE], JVT_ARR
    jne .call_cb
    mov r8d, [rsp + 144 + VAL_DATA]
    mov rax, r8
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov r9d, [r11 +  rax + HARR_LEN]
    pop r11
    xor ecx, ecx
.oa_l:
    cmp ecx, r9d
    jae .done                   ; not in observedAttributes -> skip!
    push rcx
    push r8
    push r9
    mov rdi, rbx
    mov esi, r8d
    mov edx, ecx
    lea rcx, [rsp + 24 + 72]
    call vm_harr_get
    cmp dword [rsp + 24 + 72 + VAL_TYPE], JVT_STR
    jne .oa_n
    mov rdi, [rsp + 24 + 72 + VAL_DATA]
    mov rsi, [rsp + 24 + 72 + VAL_LEN]
    mov rdx, r13
    mov rcx, r14
    call str_eq_ci
    test eax, eax
    jnz .oa_hit
.oa_n:
    pop r9
    pop r8
    pop rcx
    inc ecx
    jmp .oa_l
.oa_hit:
    pop r9
    pop r8
    pop rcx

.call_cb:
    mov rdi, rbx
    mov esi, r12d
    call vm_get_node_expando
    test eax, eax
    js .done
    mov rdi, rbx
    mov esi, eax
    lea rdx, [rel sv10_attrChgCb]
    mov ecx, 24
    lea r8, [rsp + 72]
    call vm_hobj_get
    test eax, eax
    jz .done
    cmp dword [rsp + 72 + VAL_TYPE], JVT_FN
    jne .done
    ; args[0] = name
    mov dword [rsp + 0 + VAL_TYPE], JVT_STR
    mov [rsp + 0 + VAL_DATA], r13
    mov [rsp + 0 + VAL_LEN], r14
    ; args[1] = oldVal or null
    cmp qword [rsp + 168], 0
    je .oa_old_null
    mov dword [rsp + VAL_SIZE + VAL_TYPE], JVT_STR
    mov rax, [rsp + 168]
    mov [rsp + VAL_SIZE + VAL_DATA], rax
    mov rax, [rsp + 176]
    mov [rsp + VAL_SIZE + VAL_LEN], rax
    jmp .oa_new
.oa_old_null:
    lea rdi, [rsp + VAL_SIZE]
    call val_set_js_null
.oa_new:
    ; args[2] = newVal ([rbp+16] = new_p, [rbp+24] = new_l; 0 -> null!)
    cmp qword [rbp + 16], 0
    je .oa_new_null
    mov dword [rsp + 2*VAL_SIZE + VAL_TYPE], JVT_STR
    mov rax, [rbp + 16]
    mov [rsp + 2*VAL_SIZE + VAL_DATA], rax
    mov rax, [rbp + 24]
    mov [rsp + 2*VAL_SIZE + VAL_LEN], rax
    jmp .oa_do_call
.oa_new_null:
    lea rdi, [rsp + 2*VAL_SIZE]
    call val_set_js_null
.oa_do_call:
    mov dword [rsp + 96 + VAL_TYPE], JVT_NODE
    mov [rsp + 96 + VAL_DATA], r12
    mov qword [rsp + 96 + VAL_LEN], 0
    mov rdi, rbx
    lea rsi, [rsp + 72]
    lea rdx, [rsp + 96]
    mov rcx, rsp
    mov r8d, 3
    lea r9, [rsp + 120]
    call js_call_val
.done:
    add rsp, 184
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_fast:
    ret

; Exported: es_mse_on_video_src(rdi=vm, esi=node_idx, rdx=url_ptr, rcx=url_len)
; 1) When img.src is set to a non-empty URL, dispatches "load" + .onload on the <img> element!
; 2) When video.src = "blob:assemblium/<mse_id>", calls mse_bind_node and fires "sourceopen"!
es_mse_on_video_src:
    test rcx, rcx
    jz .ret_fast
    ; Check TAG_IMG first (enqueue async load/.onload microtask so frameworks reveal loaded images AFTER sync setup!)
    mov r8, [rdi + VM_DOC]
    test r8, r8
    jz .chk_mse_len
    cmp esi, [r8 + DOC_NODE_COUNT]
    jae .chk_mse_len
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, esi
    shl rax, 7
    cmp dword [r9 + rax + NODE_TAG_ID], TAG_IMG
    jne .chk_mse_len
    mov edx, -1
    xor ecx, ecx
    mov r8d, 0x81               ; mode 0x81 = async DOM "load" + .onload
    call vm_enqueue_mt
    ret
.chk_mse_len:
    cmp rcx, 17
    jb .ret_fast
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 24
    mov rbx, rdi
    mov r12d, esi               ; video node_idx
    mov r13, rdx                ; url_ptr
    mov r14, rcx                ; url_len
    mov rdi, r13
    lea rsi, [rel sv10_blob_pfx]
    mov edx, 16
    call str_casecmp
    test rax, rax
    jnz .done
    lea rdi, [r13 + 16]
    lea rsi, [r14 - 16]
    mov rdx, rsp
    call dec_to_i64
    mov r13d, [rsp]             ; mse_id
    mov edi, r13d
    mov esi, r12d
    call mse_bind_node
    mov rax, [rbx + VM_DOC]
    mov dword [rax + DOC_DIRTY], 1
    ; Fire "sourceopen" on the bound MediaSource object!
    cmp r13d, 16
    jae .done
    lea rcx, [rel g_mse_hobjs]
    mov esi, [rcx + r13 * 4]
    test esi, esi
    js .done
    mov rdi, rbx
    lea rdx, [rel sv10_sourceopen]
    mov ecx, 10
    call _es_et_dispatch_type
.done:
    add rsp, 24
    pop r14
    pop r13
    pop r12
    pop rbx
.ret_fast:
    ret

; Helper: es_dom_qsa_subtree(rdi=vm, esi=root_idx, rdx=sel_ptr, rcx=sel_len, r8d=arr_id, r9d=max_cnt)
; Pre-order DFS over strict descendants of root_idx, pushing matching nodes to arr_id.
; Supports comma-separated selector lists (a, b) and works on detached DocumentFragments & ShadowRoots!
es_dom_qsa_subtree:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 48                 ; [rsp..23]=val, [rsp+24]=sel_ptr, [rsp+32]=sel_len, [rsp+40]=arr_id, [rsp+44]=max_cnt
    mov rbx, rdi
    mov r12d, esi
    mov [rsp + 24], rdx
    mov [rsp + 32], rcx
    mov [rsp + 40], r8d
    mov [rsp + 44], r9d

    mov r8, [rbx + VM_DOC]
    test r12d, r12d
    js .done
    cmp r12d, [r8 + DOC_NODE_COUNT]
    jae .done
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r12d
    shl rax, 7
    mov r13d, [r9 + rax + NODE_FIRST_CHILD]
.child_l:
    test r13d, r13d
    js .done
    ; Check arr len < max_cnt
    mov eax, [rsp + 40]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov ecx, [r11 +  rax + HARR_LEN]
    pop r11
    cmp ecx, [rsp + 44]
    jae .done
    ; Match r13d against comma-separated selector list
    mov r14, [rsp + 24]         ; cur_p
    mov r15, [rsp + 32]         ; rem_len
.sel_part:
    test r15, r15
    jz .sel_done
    ; Trim leading whitespace
.sp_lws:
    test r15, r15
    jz .sel_done
    cmp byte [r14], ' '
    ja .sp_scan
    inc r14
    dec r15
    jmp .sp_lws
.sp_scan:
    xor ebp, ebp
.sp_cl:
    cmp rbp, r15
    jae .sp_have
    cmp byte [r14 + rbp], ','
    je .sp_have
    inc rbp
    jmp .sp_cl
.sp_have:
    ; Trim trailing ws on part [r14, rbp)
    mov rcx, rbp
.sp_tws:
    test rcx, rcx
    jz .sp_next_p
    cmp byte [r14 + rcx - 1], ' '
    ja .sp_match
    dec rcx
    jmp .sp_tws
.sp_match:
    mov rdi, [rbx + VM_DOC]
    mov esi, r13d
    mov rdx, r14
    call dom_node_matches_simple
    test eax, eax
    jnz .hit_node
.sp_next_p:
    add r14, rbp
    sub r15, rbp
    test r15, r15
    jz .sel_done
    cmp byte [r14], ','
    jne .sel_part
    inc r14
    dec r15
    jmp .sel_part
.hit_node:
    mov dword [rsp + VAL_TYPE], JVT_NODE
    mov [rsp + VAL_DATA], r13
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 40]
    mov rdx, rsp
    call vm_harr_push
.sel_done:
    ; Recurse into r13d's children (if arr len < max_cnt)
    mov eax, [rsp + 40]
    shl rax, 5
    push r11
    mov r11, [rbx + VM_ARRS_PTR]
    mov ecx, [r11 +  rax + HARR_LEN]
    pop r11
    cmp ecx, [rsp + 44]
    jae .done
    mov rdi, rbx
    mov esi, r13d
    mov rdx, [rsp + 24]
    mov rcx, [rsp + 32]
    mov r8d, [rsp + 40]
    mov r9d, [rsp + 44]
    call es_dom_qsa_subtree
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r13d
    shl rax, 7
    mov r13d, [r9 + rax + NODE_NEXT_SIBLING]
    jmp .child_l
.done:
    add rsp, 48
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Helper: es_event_composed_path(rdi=vm, esi=ev_obj_id, rdx=out_val)
; Builds W3C Event.prototype.composedPath() array [target, ...ancestors, document, window]
es_event_composed_path:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                 ; [rsp..23]=target_val, [rsp+24..47]=tmp_val
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx

    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    mov r14d, eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    mov qword [r13 + VAL_LEN], 0
    test r14d, r14d
    js .done

    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel s_target]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .done
    cmp dword [rsp + VAL_TYPE], JVT_NODE
    je .node_path
    cmp dword [rsp + VAL_TYPE], JVT_OBJ
    je .push_self
    cmp dword [rsp + VAL_TYPE], JVT_HOBJ
    jne .done
.push_self:
    mov rdi, rbx
    mov esi, r14d
    mov rdx, rsp
    call vm_harr_push
    jmp .done

.node_path:
    mov r15d, [rsp + VAL_DATA]
    mov r12d, 64                ; max hops
.np_l:
    test r15d, r15d
    js .np_dw
    mov r8, [rbx + VM_DOC]
    cmp r15d, [r8 + DOC_NODE_COUNT]
    jae .np_dw
    mov dword [rsp + 24 + VAL_TYPE], JVT_NODE
    mov [rsp + 24 + VAL_DATA], r15
    mov qword [rsp + 24 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rsp + 24]
    call vm_harr_push
    dec r12d
    jz .np_dw
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r15d
    shl rax, 7
    mov eax, [r9 + rax + NODE_PARENT]
    test eax, eax
    jns .np_next
    mov rdi, r8
    mov esi, r15d
    call dom_get_shadow_host
.np_next:
    mov r15d, eax
    jmp .np_l
.np_dw:
    mov dword [rsp + 24 + VAL_TYPE], JVT_OBJ
    mov qword [rsp + 24 + VAL_DATA], OBJ_DOCUMENT
    mov qword [rsp + 24 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rsp + 24]
    call vm_harr_push
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov eax, [rbx + VM_WINDOW_OBJ]
    mov [rsp + 24 + VAL_DATA], rax
    mov qword [rsp + 24 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rsp + 24]
    call vm_harr_push
.done:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; W3C DOM Level 2 TreeWalker Execution: es_exec_tw_nfn(rdi=vm, esi=nfn_id, rdx=this_val, rcx=out_val)
; Supports parentNode, firstChild, lastChild, nextSibling, previousSibling, nextNode, previousNode
; with full whatToShow bitmask and optional JS filter function / {acceptNode}.
; ============================================================================
es_exec_tw_nfn:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp..23]=tmp, [rsp+24..47]=flt_val, [rsp+48..71]=arg_val, [rsp+72..95]=ret_val
    ; [rsp+96]=tw_id(4), [rsp+100]=root_idx(4), [rsp+104]=cur_idx(4), [rsp+108]=whatToShow(4), [rsp+112]=nfn_id(4)
    sub rsp, 128
    mov rbx, rdi
    mov [rsp + 112], esi
    mov r12, rdx                ; this_val
    mov r13, rcx                ; out_val

    mov rdi, r13
    call val_set_js_null
    test r12, r12
    jz .done
    cmp dword [r12 + VAL_TYPE], JVT_HOBJ
    jne .done
    mov r14d, [r12 + VAL_DATA]
    mov [rsp + 96], r14d

    ; Read root_idx (0 if document/missing)
    mov dword [rsp + 100], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_root_k]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .tw_cur
    cmp dword [rsp + VAL_TYPE], JVT_NODE
    jne .tw_cur
    mov eax, [rsp + VAL_DATA]
    mov [rsp + 100], eax

.tw_cur:
    mov dword [rsp + 104], 0
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_currentNode]
    mov ecx, 11
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .tw_what
    cmp dword [rsp + VAL_TYPE], JVT_NODE
    jne .tw_what
    mov eax, [rsp + VAL_DATA]
    mov [rsp + 104], eax

.tw_what:
    mov dword [rsp + 108], -1
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_whatToShow]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_get
    test eax, eax
    jz .tw_flt
    mov rdi, rsp
    call val_to_int
    mov [rsp + 108], eax

.tw_flt:
    lea rdi, [rsp + 24]
    call val_set_null
    mov rdi, rbx
    mov esi, r14d
    lea rdx, [rel s_filter]
    mov ecx, 6
    lea r8, [rsp + 24]
    call vm_hobj_get

    mov r8, [rbx + VM_DOC]
    mov r15d, [rsp + 104]       ; cur_idx
    test r15d, r15d
    js .done
    cmp r15d, [r8 + DOC_NODE_COUNT]
    jae .done

    mov eax, [rsp + 112]
    cmp eax, NFN_TW_PARENT
    je .tw_parent
    cmp eax, NFN_TW_FIRST
    je .tw_first
    cmp eax, NFN_TW_LAST
    je .tw_last
    cmp eax, NFN_TW_NEXTSIB
    je .tw_nextsib
    cmp eax, NFN_TW_PREVSIB
    je .tw_prevsib
    cmp eax, NFN_TW_NEXTNODE
    je .tw_nextnode
    cmp eax, NFN_TW_PREVNODE
    je .tw_prevnode
    jmp .done

.tw_parent:
    mov r9, [r8 + DOC_NODES_PTR]
.tp_l:
    cmp r15d, [rsp + 100]
    je .done
    movsxd rax, r15d
    shl rax, 7
    mov r15d, [r9 + rax + NODE_PARENT]
    test r15d, r15d
    js .done
    call .tw_accept
    cmp eax, 1
    je .tw_hit
    jmp .tp_l

.tw_first:
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r15d
    shl rax, 7
    mov r15d, [r9 + rax + NODE_FIRST_CHILD]
.tf_l:
    test r15d, r15d
    js .done
    call .tw_accept
    cmp eax, 1
    je .tw_hit
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r15d
    shl rax, 7
    mov r15d, [r9 + rax + NODE_NEXT_SIBLING]
    jmp .tf_l

.tw_last:
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r15d
    shl rax, 7
    mov r15d, [r9 + rax + NODE_LAST_CHILD]
.tl_l:
    test r15d, r15d
    js .done
    call .tw_accept
    cmp eax, 1
    je .tw_hit
    call .tw_get_prev_sib
    mov r15d, eax
    jmp .tl_l

.tw_nextsib:
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r15d
    shl rax, 7
    mov r15d, [r9 + rax + NODE_NEXT_SIBLING]
.tns_l:
    test r15d, r15d
    js .done
    call .tw_accept
    cmp eax, 1
    je .tw_hit
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r15d
    shl rax, 7
    mov r15d, [r9 + rax + NODE_NEXT_SIBLING]
    jmp .tns_l

.tw_prevsib:
.tps_l:
    call .tw_get_prev_sib
    mov r15d, eax
    test r15d, r15d
    js .done
    call .tw_accept
    cmp eax, 1
    je .tw_hit
    jmp .tps_l

.tw_nextnode:
    ; Standard W3C pre-order DFS within [rsp+100] (root_idx)
    xor ecx, ecx                ; skip_children = 0
.tnn_step:
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    test ecx, ecx
    jnz .tnn_sib
    movsxd rax, r15d
    shl rax, 7
    mov eax, [r9 + rax + NODE_FIRST_CHILD]
    test eax, eax
    js .tnn_sib
    mov r15d, eax
    jmp .tnn_chk
.tnn_sib:
    cmp r15d, [rsp + 100]
    je .done
    movsxd rax, r15d
    shl rax, 7
    mov eax, [r9 + rax + NODE_NEXT_SIBLING]
    test eax, eax
    jns .tnn_got
    movsxd rax, r15d
    shl rax, 7
    mov r15d, [r9 + rax + NODE_PARENT]
    test r15d, r15d
    js .done
    jmp .tnn_sib
.tnn_got:
    mov r15d, eax
.tnn_chk:
    call .tw_accept
    cmp eax, 1
    je .tw_hit
    xor ecx, ecx
    cmp eax, 2                  ; FILTER_REJECT -> skip subtree!
    sete cl
    jmp .tnn_step

.tw_prevnode:
    cmp r15d, [rsp + 100]
    je .done
    call .tw_get_prev_sib
    test eax, eax
    js .tpn_par
    mov r15d, eax
.tpn_deep:
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r15d
    shl rax, 7
    mov eax, [r9 + rax + NODE_LAST_CHILD]
    test eax, eax
    js .tpn_chk
    mov r15d, eax
    jmp .tpn_deep
.tpn_par:
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r15d
    shl rax, 7
    mov r15d, [r9 + rax + NODE_PARENT]
    test r15d, r15d
    js .done
.tpn_chk:
    call .tw_accept
    cmp eax, 1
    je .tw_hit
    jmp .tw_prevnode

.tw_hit:
    mov dword [r13 + VAL_TYPE], JVT_NODE
    mov [r13 + VAL_DATA], r15
    mov qword [r13 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 96]
    lea rdx, [rel s_currentNode]
    mov ecx, 11
    mov r8, r13
    call vm_hobj_set
    jmp .done

; Local helper: .tw_get_prev_sib(r15d=node_idx) -> eax = prev sibling or -1
.tw_get_prev_sib:
    mov r8, [rbx + VM_DOC]
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r15d
    shl rax, 7
    mov edx, [r9 + rax + NODE_PARENT]
    test edx, edx
    js .tgps_none
    movsxd rax, edx
    shl rax, 7
    mov edx, [r9 + rax + NODE_FIRST_CHILD]
    mov eax, -1
.tgps_l:
    test edx, edx
    js .tgps_none
    cmp edx, r15d
    je .tgps_ret
    mov eax, edx
    movsxd rcx, edx
    shl rcx, 7
    mov edx, [r9 + rcx + NODE_NEXT_SIBLING]
    jmp .tgps_l
.tgps_none:
    mov eax, -1
.tgps_ret:
    ret

; Local helper: .tw_accept(r15d=node_idx) -> eax = 1(ACCEPT), 2(REJECT), 3(SKIP)
.tw_accept:
    mov r8, [rbx + VM_DOC]
    cmp r15d, [r8 + DOC_NODE_COUNT]
    jae .ta_skip
    mov r9, [r8 + DOC_NODES_PTR]
    movsxd rax, r15d
    shl rax, 7
    mov edx, [r9 + rax + NODE_TYPE]
    ; Map internal NODE_TYPE -> whatToShow bit
    mov ecx, 1                  ; NODE_ELEMENT -> bit 0 (1)
    cmp edx, NODE_ELEMENT
    je .ta_mask
    mov ecx, 4                  ; NODE_TEXT -> bit 2 (4)
    cmp edx, NODE_TEXT
    je .ta_mask
    mov ecx, 128                ; NODE_COMMENT -> bit 7 (128)
    cmp edx, NODE_COMMENT
    je .ta_mask
    mov ecx, 256                ; NODE_DOCUMENT -> bit 8 (256)
    cmp edx, NODE_DOCUMENT
    je .ta_mask
    mov ecx, 1024               ; NODE_FRAGMENT -> bit 10 (1024)
.ta_mask:
    test [rsp + 8 + 108], ecx
    jz .ta_skip
    ; Optional JS filter function or {acceptNode}
    mov edx, [rsp + 8 + 24 + VAL_TYPE]
    cmp edx, JVT_FN
    je .ta_call_fn
    cmp edx, JVT_HOBJ
    jne .ta_ok
    mov rdi, rbx
    mov esi, [rsp + 8 + 24 + VAL_DATA]
    lea rdx, [rel s_acceptNode]
    mov ecx, 10
    lea r8, [rsp + 8]
    call vm_hobj_get
    test eax, eax
    jz .ta_ok
    cmp dword [rsp + 8 + VAL_TYPE], JVT_FN
    jne .ta_ok
    lea rsi, [rsp + 8]
    jmp .ta_invoke
.ta_call_fn:
    lea rsi, [rsp + 8 + 24]
.ta_invoke:
    mov dword [rsp + 8 + 48 + VAL_TYPE], JVT_NODE
    mov [rsp + 8 + 48 + VAL_DATA], r15
    mov qword [rsp + 8 + 48 + VAL_LEN], 0
    mov rdi, rbx
    xor edx, edx
    lea rcx, [rsp + 8 + 48]
    mov r8d, 1
    lea r9, [rsp + 8 + 72]
    call js_call_val
    lea rdi, [rsp + 8 + 72]
    call val_to_int
    ret
.ta_ok:
    mov eax, 1
    ret
.ta_skip:
    mov eax, 3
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

%ifidn __OUTPUT_FORMAT__, elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
