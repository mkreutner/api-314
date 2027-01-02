/*
 * Réalisation "simulation" de l'interface matériel.
 *
 * Remplace les broches par le terminal : les entrées se basculent au
 * clavier, les sorties s'affichent à l'écran. Le temps peut être accéléré.
 * Le moteur n'en sait rien : il ne voit que les opérations de hal.h.
 *
 * Touches :
 *   1 à 9, puis a à p : bascule une entrée (25 entrées au plus au clavier)
 *   + et -            : vitesse du temps, de x1 à x1000
 *   q                 : demande l'arrêt
 *
 * La mémoire rémanente est un petit fichier texte, lisible avec cat.
 */
#define _POSIX_C_SOURCE 200809L

#include "../hal.h"
#include "hal_sim.h"

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

#define NS_PER_SECOND 1000000000LL
#define NS_PER_MS 1000000LL

/* Période de rafraîchissement de l'écran, en temps réel : 100 ms */
#define DRAW_PERIOD_NS (100 * NS_PER_MS)
/* Nombre de voies affichées au plus par ligne */
#define MAX_SHOWN 25
/* Nombre de lignes du panneau, pour remonter le curseur avant de redessiner */
#define PANEL_LINES 9
/* Taille du tampon d'affichage */
#define PANEL_BUFFER_SIZE 2048
/* Touches qui basculent les entrées, dans l'ordre des voies */
static const char INPUT_KEYS[] = "123456789abcdefghijklmnop";
/* Vitesses proposées par les touches + et - */
static const int SPEED_STEPS[] = {1, 10, 100, 1000};
#define SPEED_STEP_COUNT ((int)(sizeof SPEED_STEPS / sizeof SPEED_STEPS[0]))
/* Vitesse maximale acceptée par hal_sim_set_speed */
#define SPEED_MAX 1000000

static bool ready = false;
static bool headless = false;
static int input_count = 0;
static int output_count = 0;
static bool *input_state = NULL;
static bool *output_state = NULL;
static long watchdog_kicks = 0;

/* Demande d'arrêt. Écrit depuis un gestionnaire de signal. */
static volatile sig_atomic_t stop_flag = 0;
static struct sigaction previous_sigint;
static struct sigaction previous_sigterm;
static bool handlers_installed = false;

/* Temps simulé : il vaut sim_base_ns à l'instant réel real_base_ns,
 * puis avance speed fois plus vite que le temps réel. */
static int64_t real_base_ns = 0;
static int64_t sim_base_ns = 0;
static int64_t sim_start_ns = 0;
static int speed = 1;

/* Terminal */
static bool keyboard_active = false;
static bool screen_active = false;
static struct termios saved_termios;
static bool termios_saved = false;
static bool panel_drawn = false;
static int64_t last_draw_real_ns = 0;
static bool exit_hook_installed = false;

static void on_stop_signal(int signal_number)
{
    (void)signal_number;
    stop_flag = 1;
}

/* Rend le temps réel de l'horloge monotone, en nanosecondes. */
static int64_t real_now_ns(void)
{
    struct timespec now;

    if (clock_gettime(CLOCK_MONOTONIC, &now) != 0) {
        return 0;
    }
    return (int64_t)now.tv_sec * NS_PER_SECOND + (int64_t)now.tv_nsec;
}

/* Rend le temps simulé, en nanosecondes. */
static int64_t sim_now_ns(void)
{
    return sim_base_ns + (real_now_ns() - real_base_ns) * speed;
}

/* Change la vitesse sans que le temps simulé recule ni saute. */
static void change_speed(int new_speed)
{
    int64_t real_ns = real_now_ns();

    sim_base_ns = sim_base_ns + (real_ns - real_base_ns) * speed;
    real_base_ns = real_ns;
    speed = new_speed;
}

/* Écrit tout un texte sur la sortie standard, sans passer par stdio. */
static void write_all(const char *text, size_t length)
{
    while (length > 0) {
        ssize_t written = write(STDOUT_FILENO, text, length);
        if (written <= 0) {
            return;
        }
        text += written;
        length -= (size_t)written;
    }
}

/* Remet le terminal dans l'état où il était avant hal_init. */
static void restore_terminal(void)
{
    static const char SHOW_CURSOR[] = "\033[?25h";

    if (termios_saved) {
        tcsetattr(STDIN_FILENO, TCSANOW, &saved_termios);
        termios_saved = false;
    }
    if (screen_active) {
        write_all(SHOW_CURSOR, sizeof SHOW_CURSOR - 1);
        screen_active = false;
    }
    keyboard_active = false;
}

/* Ajoute un texte formaté au tampon du panneau. */
static void panel_append(char *buffer, size_t *used, const char *format, ...)
{
    va_list arguments;
    int written;

    if (*used >= PANEL_BUFFER_SIZE) {
        return;
    }
    va_start(arguments, format);
    written = vsnprintf(buffer + *used, PANEL_BUFFER_SIZE - *used, format, arguments);
    va_end(arguments);
    if (written > 0) {
        *used += (size_t)written;
        if (*used > PANEL_BUFFER_SIZE) {
            *used = PANEL_BUFFER_SIZE;
        }
    }
}

/* Dessine le panneau. Le redessine sur place s'il est déjà à l'écran. */
static void draw_panel(void)
{
    char buffer[PANEL_BUFFER_SIZE];
    size_t used = 0;
    int64_t elapsed_ms = (sim_now_ns() - sim_start_ns) / NS_PER_MS;
    int shown_inputs = input_count < MAX_SHOWN ? input_count : MAX_SHOWN;
    int shown_outputs = output_count < MAX_SHOWN ? output_count : MAX_SHOWN;

    if (panel_drawn) {
        /* Remonte le curseur au début du panneau */
        panel_append(buffer, &used, "\033[%dA", PANEL_LINES);
    }

    /* \033[K efface la fin de la ligne, pour ne laisser aucun reste */
    panel_append(buffer, &used,
        "API-314, simulation        temps %02lld:%02lld:%02lld.%03lld   vitesse x%d\033[K\n",
        (long long)(elapsed_ms / 3600000), (long long)(elapsed_ms / 60000 % 60),
        (long long)(elapsed_ms / 1000 % 60), (long long)(elapsed_ms % 1000), speed);
    panel_append(buffer, &used, "\033[K\n");

    panel_append(buffer, &used, "Entrées  ");
    for (int i = 0; i < shown_inputs; i++) {
        panel_append(buffer, &used, "  %c", INPUT_KEYS[i]);
    }
    panel_append(buffer, &used, "\033[K\n         ");
    for (int i = 0; i < shown_inputs; i++) {
        panel_append(buffer, &used, "  %c", input_state[i] ? '#' : '.');
    }
    panel_append(buffer, &used, "\033[K\n\033[K\n");

    panel_append(buffer, &used, "Sorties  ");
    for (int i = 0; i < shown_outputs; i++) {
        panel_append(buffer, &used, "%3d", i + 1);
    }
    panel_append(buffer, &used, "\033[K\n         ");
    for (int i = 0; i < shown_outputs; i++) {
        panel_append(buffer, &used, "  %c", output_state[i] ? '#' : '.');
    }
    panel_append(buffer, &used, "\033[K\n\033[K\n");

    panel_append(buffer, &used,
        "Touches : 1-9 puis a-p bascule une entrée, + et - vitesse, q quitter\033[K\n");

    write_all(buffer, used);
    panel_drawn = true;
    last_draw_real_ns = real_now_ns();
}

/* Traite une touche. */
static void process_key(char key)
{
    const char *position;

    if (key == 'q') {
        stop_flag = 1;
        return;
    }

    if (key == '+' || key == '-') {
        /* Cherche le cran de vitesse actuel, puis passe au voisin */
        int step = 0;
        for (int i = 0; i < SPEED_STEP_COUNT; i++) {
            if (SPEED_STEPS[i] <= speed) {
                step = i;
            }
        }
        if (key == '+' && step < SPEED_STEP_COUNT - 1) {
            step++;
        } else if (key == '-' && step > 0) {
            step--;
        } else if (key == '-' && speed != SPEED_STEPS[0]) {
            step = 0;
        }
        if (SPEED_STEPS[step] != speed) {
            change_speed(SPEED_STEPS[step]);
        }
        return;
    }

    if (key == '\0') {
        return;
    }
    position = strchr(INPUT_KEYS, key);
    if (position != NULL) {
        int index = (int)(position - INPUT_KEYS);
        if (index < input_count) {
            input_state[index] = !input_state[index];
        }
    }
}

/* Lit les touches en attente, sans bloquer. */
static void poll_keyboard(void)
{
    char keys[32];
    ssize_t count;

    if (!keyboard_active) {
        return;
    }
    count = read(STDIN_FILENO, keys, sizeof keys);
    for (ssize_t i = 0; i < count; i++) {
        process_key(keys[i]);
    }
}

int hal_init(int n_inputs, int n_outputs)
{
    struct sigaction action;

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

    /* Le temps simulé part du temps réel, à vitesse x1 */
    speed = 1;
    real_base_ns = real_now_ns();
    sim_base_ns = real_base_ns;
    sim_start_ns = sim_base_ns;

    /* Le terminal doit retrouver son état même si le programme s'arrête
     * sans passer par hal_shutdown */
    if (!exit_hook_installed) {
        atexit(restore_terminal);
        exit_hook_installed = true;
    }

    /* Clavier : lecture touche par touche, sans écho et sans attente */
    if (!headless && isatty(STDIN_FILENO) && tcgetattr(STDIN_FILENO, &saved_termios) == 0) {
        struct termios raw = saved_termios;
        raw.c_lflag &= ~(tcflag_t)(ICANON | ECHO);
        raw.c_cc[VMIN] = 0;
        raw.c_cc[VTIME] = 0;
        if (tcsetattr(STDIN_FILENO, TCSANOW, &raw) == 0) {
            termios_saved = true;
            keyboard_active = true;
        }
    }

    /* Écran : curseur caché pendant que le panneau est redessiné */
    if (!headless && isatty(STDOUT_FILENO)) {
        static const char HIDE_CURSOR[] = "\033[?25l";
        screen_active = true;
        write_all(HIDE_CURSOR, sizeof HIDE_CURSOR - 1);
    }
    panel_drawn = false;

    ready = true;
    if (screen_active) {
        draw_panel();
    }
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

    poll_keyboard();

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

    if (screen_active && real_now_ns() - last_draw_real_ns >= DRAW_PERIOD_NS) {
        draw_panel();
    }
    return HAL_OK;
}

int64_t hal_clock_ns(void)
{
    return sim_now_ns();
}

int hal_sleep_until_ns(int64_t deadline_ns)
{
    struct timespec deadline;
    int64_t real_deadline_ns;
    int result;

    if (deadline_ns < 0) {
        return HAL_ERR_ARGUMENT;
    }
    if (deadline_ns <= sim_now_ns()) {
        return HAL_OK;
    }

    /* L'instant simulé demandé est converti en instant réel */
    real_deadline_ns = real_base_ns + (deadline_ns - sim_base_ns) / speed;
    deadline.tv_sec = (time_t)(real_deadline_ns / NS_PER_SECOND);
    deadline.tv_nsec = (long)(real_deadline_ns % NS_PER_SECOND);

    /* Une attente interrompue par un signal est abandonnée si un arrêt est
     * demandé, reprise sinon */
    do {
        result = clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &deadline, NULL);
    } while (result == EINTR && stop_flag == 0);

    return (result == 0 || result == EINTR) ? HAL_OK : HAL_ERR_SYSTEM;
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
    if (ready && screen_active) {
        /* Dernier dessin : sorties à zéro */
        if (output_count > 0) {
            memset(output_state, 0, (size_t)output_count * sizeof *output_state);
        }
        draw_panel();
    }
    restore_terminal();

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
    panel_drawn = false;
    ready = false;
}

void hal_sim_set_headless(bool value)
{
    headless = value;
}

void hal_sim_inject_key(char key)
{
    if (ready) {
        process_key(key);
    }
}

int hal_sim_set_speed(int new_speed)
{
    if (!ready) {
        return HAL_ERR_NOT_READY;
    }
    if (new_speed < 1 || new_speed > SPEED_MAX) {
        return HAL_ERR_ARGUMENT;
    }

    change_speed(new_speed);
    return HAL_OK;
}

int hal_sim_get_speed(void)
{
    return speed;
}

int hal_sim_get_output(int index)
{
    if (!ready || index < 0 || index >= output_count) {
        return -1;
    }

    return output_state[index] ? 1 : 0;
}

/* --- Mémoire rémanente : un fichier texte de cinq lignes ---
 *
 *   API314-RETAIN 2      l'en-tête et la version du format
 *   64                   le nombre de bits
 *   3735928559           la signature du programme
 *   0100...              les bits, un caractère chacun
 *   1A2B3C4D             la somme de contrôle de la signature et des bits
 */
#define RETAIN_HEADER "API314-RETAIN 2\n"
/* Place de l'en-tête, du nombre, de la signature, de la somme de contrôle
 * et des fins de ligne */
#define RETAIN_OVERHEAD 96
/* Longueur maximale du chemin du fichier, suffixe ".tmp" compris */
#define RETAIN_PATH_MAX 1024

/* Somme de contrôle CRC-32 (polynôme 0xEDB88320), calculée bit à bit */
static uint32_t crc32_of(const char *data, size_t length)
{
    uint32_t crc = 0xFFFFFFFFu;

    for (size_t i = 0; i < length; i++) {
        crc ^= (unsigned char)data[i];
        for (int k = 0; k < 8; k++) {
            crc = (crc >> 1) ^ (0xEDB88320u & (0u - (crc & 1u)));
        }
    }
    return ~crc;
}

/* Écrit tout le tampon dans le fichier. Rend false si le système refuse. */
static bool write_fully(int fd, const char *data, size_t length)
{
    size_t done = 0;

    while (done < length) {
        ssize_t written = write(fd, data + done, length - done);
        if (written < 0) {
            if (errno == EINTR) {
                continue;
            }
            return false;
        }
        done += (size_t)written;
    }
    return true;
}

int hal_retain_save(const char *name, int64_t signature, const bool *bits, int n_bits)
{
    char tmp_path[RETAIN_PATH_MAX];
    char *text;
    size_t capacity, used, checked_from;
    int fd;
    bool ok;

    if (name == NULL || name[0] == '\0' || n_bits < 0 || (n_bits > 0 && bits == NULL)) {
        return HAL_ERR_ARGUMENT;
    }
    if (snprintf(tmp_path, sizeof tmp_path, "%s.tmp", name) >= (int)sizeof tmp_path) {
        return HAL_ERR_ARGUMENT;
    }

    /* Compose le texte du fichier */
    capacity = (size_t)n_bits + RETAIN_OVERHEAD;
    text = malloc(capacity);
    if (text == NULL) {
        return HAL_ERR_SYSTEM;
    }
    used = (size_t)snprintf(text, capacity, "%s%d\n", RETAIN_HEADER, n_bits);
    /* La somme de contrôle couvre la signature et les bits */
    checked_from = used;
    used += (size_t)snprintf(text + used, capacity - used, "%lld\n", (long long)signature);
    for (int i = 0; i < n_bits; i++) {
        text[used + (size_t)i] = bits[i] ? '1' : '0';
    }
    used += (size_t)n_bits;
    uint32_t crc = crc32_of(text + checked_from, used - checked_from);
    used += (size_t)snprintf(text + used, capacity - used, "\n%08lX\n", (unsigned long)crc);

    /* Écrit un fichier temporaire, le force sur le disque, puis le renomme :
     * une coupure pendant l'écriture laisse l'ancien fichier intact. */
    fd = open(tmp_path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) {
        free(text);
        return HAL_ERR_SYSTEM;
    }
    ok = write_fully(fd, text, used);
    free(text);
    if (ok && fsync(fd) != 0) {
        ok = false;
    }
    if (close(fd) != 0) {
        ok = false;
    }
    if (ok && rename(tmp_path, name) != 0) {
        ok = false;
    }
    if (!ok) {
        unlink(tmp_path);
        return HAL_ERR_SYSTEM;
    }
    return HAL_OK;
}

int hal_retain_load(const char *name, int64_t signature, bool *bits, int n_bits)
{
    FILE *file;
    char *text;
    size_t capacity, length, pos, checked_from;
    long long stored_signature;
    const size_t header_length = strlen(RETAIN_HEADER);
    long count;
    unsigned long stored_crc;
    char *end;
    int result = HAL_ERR_BAD_DATA;

    if (name == NULL || name[0] == '\0' || n_bits < 0 || (n_bits > 0 && bits == NULL)) {
        return HAL_ERR_ARGUMENT;
    }

    file = fopen(name, "rb");
    if (file == NULL) {
        return errno == ENOENT ? HAL_ERR_NO_DATA : HAL_ERR_SYSTEM;
    }

    /* Un fichier plus long que prévu est lu tronqué, puis refusé */
    capacity = (size_t)n_bits + RETAIN_OVERHEAD;
    text = malloc(capacity + 1);
    if (text == NULL) {
        fclose(file);
        return HAL_ERR_SYSTEM;
    }
    length = fread(text, 1, capacity, file);
    text[length] = '\0';
    fclose(file);

    /* L'en-tête */
    if (length < header_length || memcmp(text, RETAIN_HEADER, header_length) != 0) {
        goto done;
    }
    pos = header_length;

    /* Le nombre de bits */
    errno = 0;
    count = strtol(text + pos, &end, 10);
    if (end == text + pos || *end != '\n' || errno != 0 || count != (long)n_bits) {
        goto done;
    }
    pos = (size_t)(end - text) + 1;
    checked_from = pos;

    /* La signature */
    errno = 0;
    stored_signature = strtoll(text + pos, &end, 10);
    if (end == text + pos || *end != '\n' || errno != 0) {
        goto done;
    }
    pos = (size_t)(end - text) + 1;

    /* Les bits */
    if (length < pos + (size_t)n_bits + 1 || text[pos + (size_t)n_bits] != '\n') {
        goto done;
    }
    for (int i = 0; i < n_bits; i++) {
        if (text[pos + (size_t)i] != '0' && text[pos + (size_t)i] != '1') {
            goto done;
        }
    }

    /* La somme de contrôle : huit chiffres hexadécimaux, puis la fin du fichier */
    errno = 0;
    stored_crc = strtoul(text + pos + (size_t)n_bits + 1, &end, 16);
    if (end != text + pos + (size_t)n_bits + 1 + 8 || *end != '\n' || end + 1 != text + length
        || errno != 0
        || stored_crc != (unsigned long)crc32_of(text + checked_from,
                                                 pos + (size_t)n_bits - checked_from)) {
        goto done;
    }

    /* Un fichier intact, mais enregistré pour un autre programme */
    if (stored_signature != (long long)signature) {
        result = HAL_ERR_MISMATCH;
        goto done;
    }

    for (int i = 0; i < n_bits; i++) {
        bits[i] = text[pos + (size_t)i] == '1';
    }
    result = HAL_OK;

done:
    free(text);
    return result;
}
