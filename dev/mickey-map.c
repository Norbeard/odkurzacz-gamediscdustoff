/* Mouse and click maps for Disney's Mickey Saves the Day.
   Compiled as 32-bit code and copied into the game. No C runtime. */

typedef int BOOL;
typedef unsigned int UINT;
typedef unsigned long DWORD;
typedef void *HWND;
typedef void *HMODULE;
typedef void *FARPROC;

typedef struct { int x, y; } POINT;
typedef struct { int left, top, right, bottom; } RECT;

#ifdef MOUSE_MAP
#define CURSOR_POS 0x100892B0
#define METRICS    0x10089294
#define CLIENT     0x100892B4
#define TO_SCREEN  0x10089290
#define GET_MODULE 0x10089140
#define GET_PROC   0x10089144
#else
#define METRICS    0x40C1D8
#define FIND_WINDOW 0x40C198
#define GET_MODULE 0x40C0FC
#define GET_PROC   0x40C054
#endif

static void *iat(unsigned addr) { return *(void **)addr; }

static HMODULE user32(void) {
    char name[11];
    HMODULE (__stdcall *getModule)(const char *) = iat(GET_MODULE);
    name[0]='u'; name[1]='s'; name[2]='e'; name[3]='r'; name[4]='3'; name[5]='2';
    name[6]='.'; name[7]='d'; name[8]='l'; name[9]='l'; name[10]=0;
    return getModule(name);
}

static FARPROC proc(const char *name) {
    FARPROC (__stdcall *getProc)(HMODULE, const char *) = iat(GET_PROC);
    HMODULE user = user32();
    if (!user) return 0;
    return getProc(user, name);
}

static HWND gameWindow(void) {
#ifdef MOUSE_MAP
    char cls[8];
    HWND (__stdcall *find)(const char *, const char *);
    char api[12];
    cls[0]='G'; cls[1]='A'; cls[2]='M'; cls[3]='E'; cls[4]='A'; cls[5]='P'; cls[6]='P'; cls[7]=0;
    api[0]='F'; api[1]='i'; api[2]='n'; api[3]='d'; api[4]='W'; api[5]='i';
    api[6]='n'; api[7]='d'; api[8]='o'; api[9]='w'; api[10]='A'; api[11]=0;
    find = (void *)proc(api);
    if (find) {
        HWND hwnd = find(cls, 0);
        if (hwnd) return hwnd;
    }
    return 0;
#else
    char cls[8];
    HWND (__stdcall *find)(const char *, const char *) = iat(FIND_WINDOW);
    cls[0]='G'; cls[1]='A'; cls[2]='M'; cls[3]='E'; cls[4]='A'; cls[5]='P'; cls[6]='P'; cls[7]=0;
    return find(cls, 0);
#endif
}

static int metrics(int index) {
    int (__stdcall *getMetrics)(int) = iat(METRICS);
    return getMetrics(index);
}

/* Fit the 640x480 picture into the desktop, keeping the 4:3 shape. */
static void pictureArea(int *dx, int *dy, int *dw, int *dh) {
    int sw = metrics(0), sh = metrics(1);
    int w = sh * 4 / 3, h = sh;
    if (w > sw) { w = sw; h = sw * 3 / 4; }
    *dw = w; *dh = h;
    *dx = (sw - w) / 2; *dy = (sh - h) / 2;
}

static int clamp(int v, int hi) {
    if (v < 0) return 0;
    if (v > hi) return hi;
    return v;
}

static void toPicture(int x, int y, int dx, int dy, int dw, int dh, int *px, int *py) {
    x = clamp(x - dx, dw - 1);
    y = clamp(y - dy, dh - 1);
    *px = x * 640 / dw;
    *py = y * 480 / dh;
}

#ifdef MOUSE_MAP
BOOL __stdcall MapCursor(POINT *p) {
    BOOL (__stdcall *getCursor)(POINT *) = iat(CURSOR_POS);
    BOOL (__stdcall *getClient)(HWND, RECT *) = iat(CLIENT);
    BOOL (__stdcall *toScreen)(HWND, POINT *) = iat(TO_SCREEN);
    HWND hwnd;
    RECT client;
    POINT origin;
    int dx, dy, dw, dh, px, py;
    if (!getCursor(p)) return 0;
    hwnd = gameWindow();
    if (!hwnd || !getClient(hwnd, &client)) return 1;
    origin.x = 0; origin.y = 0;
    toScreen(hwnd, &origin);
    /* The fullscreen window is the desktop. The picture is the 4:3 area in the middle. */
    if (client.right > 800) {
        pictureArea(&dx, &dy, &dw, &dh);
        toPicture(p->x, p->y, dx, dy, dw, dh, &px, &py);
        p->x = px; p->y = py;
        return 1;
    }
    /* A small window under the hand already has picture coordinates, once the origin is removed. */
    if (p->x >= origin.x && p->y >= origin.y && p->x < origin.x + client.right && p->y < origin.y + client.bottom)
        return 1;
    /* Magpie shows that small window enlarged on the desktop. Map the hand back, then add the origin,
       because the game subtracts the window origin from the pointer. */
    pictureArea(&dx, &dy, &dw, &dh);
    toPicture(p->x, p->y, dx, dy, dw, dh, &px, &py);
    p->x = origin.x + px;
    p->y = origin.y + py;
    return 1;
}
#else
void __stdcall MapClick(DWORD *packed) {
    BOOL (__stdcall *getClient)(HWND, RECT *);
    BOOL (__stdcall *toScreen)(HWND, POINT *);
    char api[14];
    HWND hwnd;
    RECT client;
    POINT origin;
    int x, y, dx, dy, dw, dh, px, py;
    hwnd = gameWindow();
    if (!hwnd) return;
    api[0]='G'; api[1]='e'; api[2]='t'; api[3]='C'; api[4]='l'; api[5]='i'; api[6]='e'; api[7]='n'; api[8]='t'; api[9]='R'; api[10]='e'; api[11]='c'; api[12]='t'; api[13]=0;
    getClient = (void *)proc(api);
    if (!getClient || !getClient(hwnd, &client)) return;
    /* Magpie, and the plain small window, already deliver clicks in the 640x480 picture. */
    if (client.right <= 800) return;
    api[0]='C'; api[1]='l'; api[2]='i'; api[3]='e'; api[4]='n'; api[5]='t'; api[6]='T'; api[7]='o'; api[8]='S'; api[9]='c'; api[10]='r'; api[11]='e'; api[12]='e'; api[13]='n';
    toScreen = (void *)proc(api);
    origin.x = 0; origin.y = 0;
    if (toScreen) toScreen(hwnd, &origin);
    x = (short)(*packed & 0xFFFF);
    y = (short)(*packed >> 16);
    /* The handler turns the click into screen coordinates after this map, so undo the origin first. */
    pictureArea(&dx, &dy, &dw, &dh);
    toPicture(x + origin.x, y + origin.y, dx, dy, dw, dh, &px, &py);
    *packed = ((DWORD)(px & 0xFFFF)) | ((DWORD)(py & 0xFFFF) << 16);
}
#endif
