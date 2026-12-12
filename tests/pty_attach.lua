-- Headless PTY client for tmux E2E tests.
-- Allocates a real PTY, runs `tmux -S <sock> attach -t <session>`, and answers
-- standard terminal capability queries (DA1, DA2, XTVERSION, Kitty kbd/gfx, OSC 11, CSI 16t)
-- so apps like Yazi that use tmux allow-passthrough don't hit their 5s probe timeout.

local ffi = require("ffi")
local bit = require("bit")

ffi.cdef[[
  typedef int pid_t;
  typedef long ssize_t;
  typedef unsigned long size_t;

  struct winsize {
    unsigned short ws_row;
    unsigned short ws_col;
    unsigned short ws_xpixel;
    unsigned short ws_ypixel;
  };

  struct pollfd {
    int fd;
    short events;
    short revents;
  };

  int posix_openpt(int flags);
  int grantpt(int fd);
  int unlockpt(int fd);
  char *ptsname(int fd);
  int open(const char *path, int oflag, ...);
  int close(int fd);
  int dup2(int oldfd, int newfd);
  pid_t fork(void);
  pid_t setsid(void);
  int ioctl(int fd, unsigned long request, ...);
  int execvp(const char *file, char *const argv[]);
  void _exit(int status);
  int poll(struct pollfd *fds, unsigned long nfds, int timeout);
  ssize_t read(int fd, void *buf, size_t count);
  ssize_t write(int fd, const void *buf, size_t count);
  int kill(pid_t pid, int sig);
]]

local sock = arg[1]
local session = arg[2] or "kak"
if not sock then
  io.stderr:write("usage: luajit pty_attach.lua <tmux-sock> [session]\n")
  os.exit(2)
end

local is_osx = (ffi.os == "OSX")
local O_RDWR = 2
local O_NOCTTY = is_osx and 0x20000 or 0x100
local TIOCSCTTY = is_osx and 0x20007461 or 0x540E
local TIOCSWINSZ = is_osx and 0x80087467 or 0x5414
local POLLIN = 1

local master = ffi.C.posix_openpt(bit.bor(O_RDWR, O_NOCTTY))
assert(master >= 0, "posix_openpt failed")
assert(ffi.C.grantpt(master) == 0, "grantpt failed")
assert(ffi.C.unlockpt(master) == 0, "unlockpt failed")
local slave_name = ffi.string(ffi.C.ptsname(master))

local ws = ffi.new("struct winsize")
ws.ws_row = 40
ws.ws_col = 120
ws.ws_xpixel = 960
ws.ws_ypixel = 640
ffi.C.ioctl(master, TIOCSWINSZ, ws)

local pid = ffi.C.fork()
assert(pid >= 0, "fork failed")

if pid == 0 then
  ffi.C.close(master)
  ffi.C.setsid()
  local slave = ffi.C.open(slave_name, O_RDWR)
  if slave < 0 then ffi.C._exit(126) end
  ffi.C.ioctl(slave, TIOCSCTTY, ffi.cast("void*", 0))
  ffi.C.ioctl(slave, TIOCSWINSZ, ws)
  ffi.C.dup2(slave, 0)
  ffi.C.dup2(slave, 1)
  ffi.C.dup2(slave, 2)
  if slave > 2 then ffi.C.close(slave) end

  local argv = ffi.new("const char*[7]", {
    "tmux", "-S", sock, "attach", "-t", session, nil
  })
  ffi.C.execvp("tmux", ffi.cast("char* const*", argv))
  ffi.C._exit(127)
end

local function reply(s)
  ffi.C.write(master, s, #s)
end

local buf = ffi.new("char[8192]")
local pfd = ffi.new("struct pollfd[1]")
pfd[0].fd = master
pfd[0].events = POLLIN

local tail = ""
local deadline = os.time() + 30

while os.time() < deadline do
  local r = ffi.C.poll(pfd, 1, 100)
  if r > 0 then
    local n = tonumber(ffi.C.read(master, buf, 8192))
    if not n or n <= 0 then break end
    local chunk = tail .. ffi.string(buf, n)

    if chunk:find("\27%[>0?q") then
      reply("\27P>|tmux-e2e\27\\")
    end
    if chunk:find("\27%[>0?c") then
      reply("\27[>1;10;0c")
    end
    if chunk:find("\27%[0?c") then
      reply("\27[?62;22c")
    end
    if chunk:find("\27%[%?u") then
      reply("\27[?0u")
    end
    if chunk:find("\27%[16t") then
      reply("\27[6;16;8t")
    end
    if chunk:find("\27%[14t") then
      reply("\27[4;640;960t")
    end
    if chunk:find("\27%]11;%?") then
      reply("\27]11;rgb:1818/1818/1818\27\\")
    end
    if chunk:find("\27%[6n") then
      reply("\27[1;1R")
    end
    if chunk:find("\27_Gi=31") then
      reply("\27_Gi=31;OK\27\\")
    end

    tail = (#chunk > 64) and chunk:sub(-64) or chunk
  elseif r < 0 then
    break
  end
end

ffi.C.kill(pid, 15)
ffi.C.close(master)
