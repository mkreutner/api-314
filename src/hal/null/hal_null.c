/*
 * Réalisation vide de l'interface matériel.
 *
 * Les entrées valent toujours zéro. Les sorties sont mémorisées sans être
 * montrées. L'horloge et l'attente sont celles du système.
 * Sert aux tests et à l'intégration continue, qui n'ont ni clavier ni écran.
 */
#define _POSIX_C_SOURCE 200809L

#include "../hal.h"

#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define NS_PER_SECOND 1000000000LL

static bool ready = false;
static int input_count = 0;
static int output_count = 0;
/* Dernier état écrit sur les sorties */
static bool *output_state = NULL;
/* Nombre d'appels à hal_watchdog_kick depuis hal_init */
static long watchdog_kicks = 0;

int hal_init(int n_inputs, int n_outputs)
{
    if (n_inputs < 0 || n_outputs < 0) {
        return HAL_ERR_ARGUMENT;
    }

    /* Un second appel repart d'un état propre */
    hal_shutdown();

    if (n_outputs > 0) {
        output_state = calloc((size_t)n_outputs, sizeof *output_state);
        if (output_state == NULL) {
            return HAL_ERR_SYSTEM;
        }
    }

    input_count = n_inputs;
    output_count = n_outputs;
    watchdog_kicks = 0;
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

    for (int i = 0; i < n_inputs; i++) {
        inputs[i] = false;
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

void hal_shutdown(void)
{
    free(output_state);
    output_state = NULL;
    input_count = 0;
    output_count = 0;
    ready = false;
}
