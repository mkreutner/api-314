/*
 * Réalisation vide de l'interface matériel.
 *
 * Les entrées valent zéro tant qu'un test ne les a pas fixées. Les sorties
 * sont mémorisées sans être montrées. L'horloge et l'attente sont celles du
 * système. La mémoire rémanente est gardée en mémoire vive : elle survit à
 * hal_shutdown, ce qui permet à un test de simuler une coupure de courant.
 * Sert aux tests et à l'intégration continue, qui n'ont ni clavier ni écran.
 */
#define _POSIX_C_SOURCE 200809L

#include "../hal.h"
#include "hal_null.h"

#include <errno.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define NS_PER_SECOND 1000000000LL

static bool ready = false;
static int input_count = 0;
static int output_count = 0;
/* Valeurs que les entrées rendront à la prochaine lecture */
static bool *input_state = NULL;
/* Dernier état écrit sur les sorties */
static bool *output_state = NULL;
/* Nombre d'appels à hal_watchdog_kick depuis hal_init */
static long watchdog_kicks = 0;
/* Passe à 1 quand un arrêt est demandé. Écrit depuis un gestionnaire de signal. */
static volatile sig_atomic_t stop_flag = 0;
/* Gestionnaires de signaux en place avant hal_init, remis par hal_shutdown */
static struct sigaction previous_sigint;
static struct sigaction previous_sigterm;
static bool handlers_installed = false;
/* Mémoire rémanente simulée. retain_count vaut -1 tant que rien n'est enregistré. */
static bool *retain_store = NULL;
static int retain_count = -1;
static int64_t retain_signature = 0;
static bool retain_damaged = false;
/* Nombre d'enregistrements réussis depuis le lancement du programme */
static long retain_saves = 0;

/* Gestionnaire de signal : ne fait que lever le drapeau d'arrêt */
static void on_stop_signal(int signal_number)
{
    (void)signal_number;
    stop_flag = 1;
}

int hal_init(int n_inputs, int n_outputs)
{
    if (n_inputs < 0 || n_outputs < 0) {
        return HAL_ERR_ARGUMENT;
    }

    /* Un second appel repart d'un état propre */
    hal_shutdown();

    if (n_inputs > 0) {
        input_state = calloc((size_t)n_inputs, sizeof *input_state);
        if (input_state == NULL) {
            return HAL_ERR_SYSTEM;
        }
    }
    if (n_outputs > 0) {
        output_state = calloc((size_t)n_outputs, sizeof *output_state);
        if (output_state == NULL) {
            free(input_state);
            input_state = NULL;
            return HAL_ERR_SYSTEM;
        }
    }

    /* Ctrl-C et la demande d'arrêt du système lèvent le drapeau d'arrêt */
    struct sigaction action;
    memset(&action, 0, sizeof action);
    action.sa_handler = on_stop_signal;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGINT, &action, &previous_sigint) != 0
        || sigaction(SIGTERM, &action, &previous_sigterm) != 0) {
        free(input_state);
        input_state = NULL;
        free(output_state);
        output_state = NULL;
        return HAL_ERR_SYSTEM;
    }
    handlers_installed = true;

    input_count = n_inputs;
    output_count = n_outputs;
    watchdog_kicks = 0;
    stop_flag = 0;
    ready = true;
    return HAL_OK;
}

int hal_read_inputs(bool *inputs, int n_inputs)
{
    if (!ready) {
        return HAL_ERR_NOT_READY;
    }
    if (n_inputs != input_count || (n_inputs > 0 && inputs == NULL)) {
        return HAL_ERR_ARGUMENT;
    }

    if (n_inputs > 0) {
        memcpy(inputs, input_state, (size_t)n_inputs * sizeof *inputs);
    }
    return HAL_OK;
}

int hal_write_outputs(const bool *outputs, int n_outputs)
{
    if (!ready) {
        return HAL_ERR_NOT_READY;
    }
    if (n_outputs != output_count || (n_outputs > 0 && outputs == NULL)) {
        return HAL_ERR_ARGUMENT;
    }

    if (n_outputs > 0) {
        memcpy(output_state, outputs, (size_t)n_outputs * sizeof *output_state);
    }
    return HAL_OK;
}

int64_t hal_clock_ns(void)
{
    struct timespec now;

    if (clock_gettime(CLOCK_MONOTONIC, &now) != 0) {
        return 0;
    }
    return (int64_t)now.tv_sec * NS_PER_SECOND + (int64_t)now.tv_nsec;
}

int hal_sleep_until_ns(int64_t deadline_ns)
{
    struct timespec deadline;
    int result;

    if (deadline_ns < 0) {
        return HAL_ERR_ARGUMENT;
    }

    deadline.tv_sec = (time_t)(deadline_ns / NS_PER_SECOND);
    deadline.tv_nsec = (long)(deadline_ns % NS_PER_SECOND);

    /* Une attente interrompue par un signal est reprise jusqu'à l'instant voulu */
    do {
        result = clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &deadline, NULL);
    } while (result == EINTR);

    return result == 0 ? HAL_OK : HAL_ERR_SYSTEM;
}

int hal_watchdog_kick(void)
{
    if (!ready) {
        return HAL_ERR_NOT_READY;
    }

    watchdog_kicks++;
    return HAL_OK;
}

bool hal_stop_requested(void)
{
    return stop_flag != 0;
}

void hal_shutdown(void)
{
    if (handlers_installed) {
        sigaction(SIGINT, &previous_sigint, NULL);
        sigaction(SIGTERM, &previous_sigterm, NULL);
        handlers_installed = false;
    }

    free(input_state);
    input_state = NULL;
    free(output_state);
    output_state = NULL;
    input_count = 0;
    output_count = 0;
    ready = false;
}

int hal_null_set_input(int index, bool value)
{
    if (!ready) {
        return HAL_ERR_NOT_READY;
    }
    if (index < 0 || index >= input_count) {
        return HAL_ERR_ARGUMENT;
    }

    input_state[index] = value;
    return HAL_OK;
}

int hal_null_get_output(int index)
{
    if (!ready || index < 0 || index >= output_count) {
        return -1;
    }

    return output_state[index] ? 1 : 0;
}

long hal_null_get_watchdog_kicks(void)
{
    return watchdog_kicks;
}

void hal_null_request_stop(void)
{
    stop_flag = 1;
}

int hal_retain_save(const char *name, int64_t signature, const bool *bits, int n_bits)
{
    bool *copy = NULL;

    if (name == NULL || n_bits < 0 || (n_bits > 0 && bits == NULL)) {
        return HAL_ERR_ARGUMENT;
    }

    if (n_bits > 0) {
        copy = malloc((size_t)n_bits * sizeof *copy);
        if (copy == NULL) {
            return HAL_ERR_SYSTEM;
        }
        memcpy(copy, bits, (size_t)n_bits * sizeof *copy);
    }

    free(retain_store);
    retain_store = copy;
    retain_count = n_bits;
    retain_signature = signature;
    retain_damaged = false;
    retain_saves++;
    return HAL_OK;
}

int hal_retain_load(const char *name, int64_t signature, bool *bits, int n_bits)
{
    if (name == NULL || n_bits < 0 || (n_bits > 0 && bits == NULL)) {
        return HAL_ERR_ARGUMENT;
    }
    if (retain_count < 0) {
        return HAL_ERR_NO_DATA;
    }
    if (retain_damaged || retain_count != n_bits) {
        return HAL_ERR_BAD_DATA;
    }
    if (retain_signature != signature) {
        return HAL_ERR_MISMATCH;
    }

    if (n_bits > 0) {
        memcpy(bits, retain_store, (size_t)n_bits * sizeof *bits);
    }
    return HAL_OK;
}

void hal_null_retain_erase(void)
{
    free(retain_store);
    retain_store = NULL;
    retain_count = -1;
    retain_damaged = false;
}

void hal_null_retain_damage(void)
{
    retain_damaged = true;
}

long hal_null_get_retain_saves(void)
{
    return retain_saves;
}
