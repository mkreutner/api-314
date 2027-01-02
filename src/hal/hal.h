/*
 * Interface matériel d'API-314.
 *
 * Frontière entre le moteur de l'automate et le monde extérieur.
 * Chaque réalisation (vide, simulation, Raspberry Pi) fournit ces dix
 * opérations, et rien d'autre. Le moteur ne connaît que ce fichier.
 */
#ifndef API314_HAL_H
#define API314_HAL_H

#include <stdbool.h>
#include <stdint.h>

/* Codes de retour. Les mêmes valeurs sont déclarées dans hal.f90. */
#define HAL_OK            0 /* tout va bien */
#define HAL_ERR_ARGUMENT  1 /* argument refusé */
#define HAL_ERR_NOT_READY 2 /* hal_init n'a pas été appelé */
#define HAL_ERR_SYSTEM    3 /* le système a refusé l'opération */
#define HAL_ERR_NO_DATA   4 /* rien n'a encore été enregistré */
#define HAL_ERR_BAD_DATA  5 /* l'enregistrement est abîmé, ou d'une autre taille */
#define HAL_ERR_MISMATCH  6 /* l'enregistrement porte une autre signature */

/* Prépare les entrées et les sorties. Toutes les sorties sont mises à zéro. */
int hal_init(int n_inputs, int n_outputs);

/* Lit toutes les entrées d'un coup. n_inputs doit être celui de hal_init. */
int hal_read_inputs(bool *inputs, int n_inputs);

/* Écrit toutes les sorties d'un coup. n_outputs doit être celui de hal_init. */
int hal_write_outputs(const bool *outputs, int n_outputs);

/* Rend le temps de l'horloge monotone, en nanosecondes. Ne recule jamais. */
int64_t hal_clock_ns(void);

/* Attend jusqu'à l'instant donné. Revient aussitôt s'il est déjà passé. */
int hal_sleep_until_ns(int64_t deadline_ns);

/* Signale que l'automate est vivant. */
int hal_watchdog_kick(void);

/* Dit si un arrêt a été demandé de l'extérieur depuis hal_init,
 * par exemple par Ctrl-C. Le moteur doit alors finir son tour et s'arrêter. */
bool hal_stop_requested(void);

/* Met les sorties à zéro et libère le matériel. */
void hal_shutdown(void);

/*
 * Mémoire rémanente : elle survit à l'arrêt de l'automate et à une coupure
 * de courant. Ces deux opérations ne dépendent pas de hal_init.
 * name désigne l'enregistrement ; pour une réalisation sur disque, c'est
 * le chemin d'un fichier.
 * signature identifie le programme pour lequel les bits sont enregistrés :
 * elle est rangée avec eux, et contrôlée à la relecture.
 */

/* Enregistre n_bits bits. Un enregistrement interrompu laisse intact
 * l'enregistrement précédent. */
int hal_retain_save(const char *name, int64_t signature, const bool *bits, int n_bits);

/* Relit n_bits bits. Rend HAL_ERR_NO_DATA si rien n'a été enregistré,
 * HAL_ERR_BAD_DATA si l'enregistrement est abîmé ou s'il ne contient pas
 * exactement n_bits bits, HAL_ERR_MISMATCH s'il porte une autre signature.
 * En cas d'erreur, bits n'est pas modifié. */
int hal_retain_load(const char *name, int64_t signature, bool *bits, int n_bits);

#endif /* API314_HAL_H */
