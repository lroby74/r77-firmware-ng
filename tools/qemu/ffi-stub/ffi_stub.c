/*
 * Implementazione finta di libffi: vedi ffi.h. Serve solo a far linkare glib
 * (gobject) nel sandbox; QEMU in user-mode non arriva mai qui.
 */
#include "ffi.h"

#include <stddef.h>

ffi_type ffi_type_void = { 1, 1, 0, NULL };
ffi_type ffi_type_uint8 = { 1, 1, 0, NULL };
ffi_type ffi_type_sint8 = { 1, 1, 0, NULL };
ffi_type ffi_type_uint16 = { 2, 2, 0, NULL };
ffi_type ffi_type_sint16 = { 2, 2, 0, NULL };
ffi_type ffi_type_uint32 = { 4, 4, 0, NULL };
ffi_type ffi_type_sint32 = { 4, 4, 0, NULL };
ffi_type ffi_type_uint64 = { 8, 8, 0, NULL };
ffi_type ffi_type_sint64 = { 8, 8, 0, NULL };
ffi_type ffi_type_float = { 4, 4, 0, NULL };
ffi_type ffi_type_double = { 8, 8, 0, NULL };
ffi_type ffi_type_longdouble = { 16, 16, 0, NULL };
ffi_type ffi_type_pointer = { sizeof(void *), sizeof(void *), 0, NULL };
ffi_type ffi_type_uint = { sizeof(unsigned), sizeof(unsigned), 0, NULL };
ffi_type ffi_type_sint = { sizeof(int), sizeof(int), 0, NULL };
ffi_type ffi_type_ulong = { sizeof(unsigned long), sizeof(unsigned long), 0, NULL };
ffi_type ffi_type_slong = { sizeof(long), sizeof(long), 0, NULL };

ffi_status ffi_prep_cif(ffi_cif *cif, ffi_abi abi, unsigned nargs,
                        ffi_type *rtype, ffi_type **atypes)
{
  if (cif) {
    cif->abi = abi;
    cif->nargs = nargs;
    cif->rtype = rtype;
    cif->arg_types = atypes;
  }
  return FFI_OK;
}

ffi_status ffi_prep_cif_var(ffi_cif *cif, ffi_abi abi, unsigned nfixedargs,
                            unsigned ntotalargs, ffi_type *rtype,
                            ffi_type **atypes)
{
  (void)nfixedargs;
  return ffi_prep_cif(cif, abi, ntotalargs, rtype, atypes);
}

void ffi_call(ffi_cif *cif, void (*fn)(void), void *rvalue, void **avalue)
{
  (void)cif;
  (void)fn;
  (void)rvalue;
  (void)avalue;
}

void *ffi_closure_alloc(size_t size, void **code)
{
  (void)size;
  if (code)
    *code = NULL;
  return NULL;
}

void ffi_closure_free(void *writable) { (void)writable; }

ffi_status ffi_prep_closure_loc(ffi_closure *closure, ffi_cif *cif,
                                void (*fun)(ffi_cif *, void *, void **, void *),
                                void *user_data, void *codeloc)
{
  (void)closure;
  (void)cif;
  (void)fun;
  (void)user_data;
  (void)codeloc;
  return FFI_OK;
}
