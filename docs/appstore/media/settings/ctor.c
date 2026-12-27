extern void bigStart(void); __attribute__((constructor)) static void go(void) { bigStart(); }
