/*
 * Fonctions propres à la simulation, réservées aux tests.
 *
 * Elles ne font pas partie de l'interface matériel : le moteur ne connaît
 * que hal.h et ne peut pas les appeler.
 */
#ifndef API314_HAL_SIM_H
#define API314_HAL_SIM_H

#include <stdbool.h>

/* Active ou non le mode sans terminal : ni clavier, ni affichage.
 * À appeler avant hal_init. Sert aux tests et à l'intégration continue. */
void hal_sim_set_headless(bool headless);

/* Traite une touche comme si elle venait du clavier. */
void hal_sim_inject_key(char key);

/* Fixe la vitesse du temps simulé : 1 pour le temps réel.
 * Rend un code de retour de hal.h. */
int hal_sim_set_speed(int speed);

/* Rend la vitesse du temps simulé. */
int hal_sim_get_speed(void);

/* Rend le dernier état écrit sur la sortie : 1 ou 0.
 * index part de zéro. Rend -1 si l'appel est refusé. */
int hal_sim_get_output(int index);

#endif /* API314_HAL_SIM_H */
