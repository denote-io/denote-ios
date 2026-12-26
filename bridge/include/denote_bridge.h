#ifndef DENOTE_BRIDGE_H
#define DENOTE_BRIDGE_H

/// Runs a bridge method with a JSON object of arguments and returns a JSON envelope:
/// {"ok": value} or {"error": {"kind": "...", "message": "..."}}.
/// Never null. Blocks until the method is done. Release the result with denote_free.
char *_Nonnull denote_call(const char *_Nonnull method, const char *_Nonnull args);

void denote_free(char *_Nullable text);

#endif
