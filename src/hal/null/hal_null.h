/*
 * Fonctions propres à la réalisation vide, réservées aux tests.
 *
 * Elles ne font pas partie de l'interface matériel : le moteur ne connaît
 * que hal.h et ne peut pas les appeler. Elles permettent à un test de
 * fixer ce que les entrées rendront, et de relire ce qui a été écrit sur
 * les sorties.
 */
#ifndef API314_HAL_NULL_H
#define API314_HAL_NULL_H

#include <stdbool.h>

/* Fixe la valeur que l'entrée rendra à la prochaine lecture.
 * index part de zéro. Rend un code de retour de hal.h. */
int hal_null_set_input(int index, bool value);

/* Rend le dernier état écrit sur la sortie : 1 ou 0.
 * index part de zéro. Rend -1 si l'appel est refusé. */
int hal_null_get_output(int index);

/* Rend le nombre d'appels à hal_watchdog_kick depuis hal_init. */
long hal_null_get_watchdog_kicks(void);

/* Simule une demande d'arrêt venue de l'extérieur. */
void hal_null_request_stop(void);

/* Efface la mémoire rémanente simulée, comme si rien n'avait été enregistré. */
void hal_null_retain_erase(void);

/* Abîme la mémoire rémanente simulée : la prochaine relecture sera refusée. */
void hal_null_retain_damage(void);

/* Rend le nombre d'enregistrements réussis depuis le lancement du programme. */
long hal_null_get_retain_saves(void);

#endif /* API314_HAL_NULL_H */
