#ifndef SF_BRIDGE_H
#define SF_BRIDGE_H
#ifdef __cplusplus
extern "C" {
#endif
/// Starts Stockfish on a background thread. argv0 should be the app executable path
/// so Stockfish looks for its .nnue files in the app bundle.
void sf_start(const char *argv0);
/// Sends one UCI command (no trailing newline needed).
void sf_send(const char *cmd);
/// File descriptor that Stockfish's output can be read from.
int sf_output_fd(void);
#ifdef __cplusplus
}
#endif
#endif
