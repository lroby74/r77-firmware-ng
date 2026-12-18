/*
 * libffi minima: serve solo a far compilare glib 2.74 nel sandbox, dove
 * libffi (autotools) non si puo' costruire. QEMU in user-mode non usa
 * GObject ne' le chiusure (ffi_closure_*), quindi le funzioni qui sotto non
 * vengono mai eseguite: sono stub per il linker.
 *
 * Non e' libffi: non chiamarla da codice che deve davvero fare chiamate
 * dinamiche.
 */
#ifndef FFI_H
#define FFI_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FFI_VERSION "3.4.4"

typedef enum { FFI_OK = 0, FFI_BAD_TYPEDEF, FFI_BAD_ABI } ffi_status;

typedef enum {
  FFI_FIRST_ABI = 1,
  FFI_SYSV,
  FFI_UNIX64,
  FFI_VFP,
  FFI_DEFAULT_ABI = FFI_SYSV,
  FFI_LAST_ABI
} ffi_abi;

typedef enum {
  FFI_TYPE_VOID = 0,
  FFI_TYPE_INT,
  FFI_TYPE_FLOAT,
  FFI_TYPE_DOUBLE,
  FFI_TYPE_LONGDOUBLE,
  FFI_TYPE_UINT8,
  FFI_TYPE_SINT8,
  FFI_TYPE_UINT16,
  FFI_TYPE_SINT16,
  FFI_TYPE_UINT32,
  FFI_TYPE_SINT32,
  FFI_TYPE_UINT64,
  FFI_TYPE_SINT64,
  FFI_TYPE_STRUCT,
  FFI_TYPE_POINTER,
  FFI_TYPE_COMPLEX
} ffi_type_code;

typedef struct _ffi_type {
  size_t size;
  unsigned short alignment;
  unsigned short type;
  struct _ffi_type **elements;
} ffi_type;

typedef struct {
  ffi_abi abi;
  unsigned nargs;
  ffi_type **arg_types;
  ffi_type *rtype;
  unsigned bytes;
  unsigned flags;
} ffi_cif;

typedef struct ffi_closure ffi_closure;
typedef void (*ffi_fn)(void);

#ifdef __x86_64__
typedef unsigned long ffi_arg;
typedef signed long ffi_sarg;
#else
typedef unsigned int ffi_arg;
typedef signed int ffi_sarg;
#endif

/* i tipi che glib usa (gobject/gclosure.c e gboxed.c) */
extern ffi_type ffi_type_void, ffi_type_uint8, ffi_type_sint8, ffi_type_uint16,
  ffi_type_sint16, ffi_type_uint32, ffi_type_sint32, ffi_type_uint64,
  ffi_type_sint64, ffi_type_float, ffi_type_double, ffi_type_pointer,
  ffi_type_longdouble, ffi_type_uint, ffi_type_sint, ffi_type_ulong,
  ffi_type_slong;

#define FFI_CLOSURES 1
#define FFI_TRAMPOLINE_SIZE 24
#define FFI_NATIVE_RAW_API 0

ffi_status ffi_prep_cif(ffi_cif *cif, ffi_abi abi, unsigned nargs,
                        ffi_type *rtype, ffi_type **atypes);
ffi_status ffi_prep_cif_var(ffi_cif *cif, ffi_abi abi, unsigned nfixedargs,
                            unsigned ntotalargs, ffi_type *rtype,
                            ffi_type **atypes);
void ffi_call(ffi_cif *cif, void (*fn)(void), void *rvalue, void **avalue);
void *ffi_closure_alloc(size_t size, void **code);
void ffi_closure_free(void *writable);
ffi_status ffi_prep_closure_loc(ffi_closure *closure, ffi_cif *cif,
                                void (*fun)(ffi_cif *, void *, void **, void *),
                                void *user_data, void *codeloc);

#ifdef __cplusplus
}
#endif

#endif /* FFI_H */
