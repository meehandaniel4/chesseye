// Runs Stockfish's normal UCI loop on a thread, wired to pipes instead of a terminal.
#include "sf_bridge.h"
#include <cstdio>
#include <string>
#include <thread>
#include <unistd.h>

int sf_main(int argc, char *argv[]);  // Stockfish's main(), renamed with -Dmain=sf_main

static int g_in[2] = {-1, -1};
static int g_out[2] = {-1, -1};
static std::string g_argv0;

extern "C" void sf_start(const char *argv0) {
    if (g_in[0] != -1) return;
    pipe(g_in);
    pipe(g_out);
    dup2(g_in[0], STDIN_FILENO);
    dup2(g_out[1], STDOUT_FILENO);
    setvbuf(stdout, nullptr, _IONBF, 0);
    g_argv0 = argv0 ? argv0 : "stockfish";
    std::thread([] {
        char *argv[] = {const_cast<char *>(g_argv0.c_str()), nullptr};
        sf_main(1, argv);
    }).detach();
}

extern "C" void sf_send(const char *cmd) {
    std::string s(cmd);
    s.push_back('\n');
    const char *p = s.data();
    size_t left = s.size();
    while (left > 0) {
        ssize_t n = write(g_in[1], p, left);
        if (n <= 0) break;
        p += n;
        left -= (size_t) n;
    }
}

extern "C" int sf_output_fd(void) { return g_out[0]; }
