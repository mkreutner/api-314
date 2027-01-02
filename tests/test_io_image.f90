!> Tests de l'image mémoire des entrées, des sorties et des bits de mémoire.
!> Le programme s'arrête avec un code d'erreur au premier test qui échoue.
program test_io_image
  use, intrinsic :: iso_fortran_env, only: error_unit, output_unit
  use, intrinsic :: iso_c_binding, only: c_int, c_bool
  use api314_io_image, only: io_image_t, IO_OK, IO_ERR_ARGUMENT, &
    IO_ERR_NOT_READY, IO_ERR_INDEX, IO_ERR_HAL
  use api314_hal, only: hal_init, hal_shutdown, HAL_OK
  use api314_hal_null_test, only: hal_null_set_input, hal_null_get_output
  implicit none

  ! Nombre de voies utilisé par les tests
  integer, parameter :: N_IN = 4
  integer, parameter :: N_OUT = 3
  integer, parameter :: N_MEM = 8
  integer, parameter :: N_LOC = 5

  call test_not_ready()
  call test_init()
  call test_input_seen_at_next_read()
  call test_output_applied_at_write()
  call test_index_bounds()
  call test_hardware_failure()
  call test_memory_bits()
  call test_memory_bounds()
  call test_resets()
  call test_retained_exchange()
  call test_local_bits()
  call test_initial_values()

  write(output_unit, '(a)') 'test_io_image : 12 tests réussis'

contains

  !> Arrête le programme si la condition est fausse.
  subroutine check(condition, label)
    logical, intent(in) :: condition
    character(len=*), intent(in) :: label

    if (.not. condition) then
      write(error_unit, '(a,a)') 'ECHEC : ', label
      error stop 1
    end if
  end subroutine check

  !> Prépare le matériel et une image de N_IN entrées et N_OUT sorties.
  subroutine setup(image)
    type(io_image_t), intent(inout) :: image
    integer :: status

    call check(hal_init(int(N_IN, c_int), int(N_OUT, c_int)) == HAL_OK, &
      'préparation : hal_init réussit')
    call image%init(N_IN, N_OUT, N_MEM, N_LOC, status)
    call check(status == IO_OK, 'préparation : init réussit')
  end subroutine setup

  subroutine test_not_ready()
    type(io_image_t) :: image
    integer :: status
    logical :: value

    call image%read_inputs(status)
    call check(status == IO_ERR_NOT_READY, 'lire le matériel avant init est refusé')
    call image%write_outputs(status)
    call check(status == IO_ERR_NOT_READY, 'écrire le matériel avant init est refusé')
    value = image%input(1, status)
    call check(status == IO_ERR_NOT_READY, 'lire une entrée avant init est refusé')
    call check(.not. value, 'une lecture refusée rend faux')
    call image%set_output(1, .true., status)
    call check(status == IO_ERR_NOT_READY, 'écrire une sortie avant init est refusé')
    call check(image%input_count() == 0, 'une image non prête a zéro entrée')
  end subroutine test_not_ready

  subroutine test_init()
    type(io_image_t) :: image
    integer :: status, i

    call image%init(-1, N_OUT, N_MEM, N_LOC, status)
    call check(status == IO_ERR_ARGUMENT, 'un nombre d''entrées négatif est refusé')
    call image%init(N_IN, -1, N_MEM, N_LOC, status)
    call check(status == IO_ERR_ARGUMENT, 'un nombre de sorties négatif est refusé')
    call image%init(N_IN, N_OUT, -1, N_LOC, status)
    call check(status == IO_ERR_ARGUMENT, 'un nombre de bits de mémoire négatif est refusé')
    call image%init(N_IN, N_OUT, N_MEM, -1, status)
    call check(status == IO_ERR_ARGUMENT, 'un nombre de bits locaux négatif est refusé')

    call image%init(N_IN, N_OUT, N_MEM, N_LOC, status)
    call check(status == IO_OK, 'init réussit')
    call check(image%input_count() == N_IN, 'le nombre d''entrées est le bon')
    call check(image%output_count() == N_OUT, 'le nombre de sorties est le bon')
    do i = 1, N_IN
      call check(.not. image%input(i), 'après init, les entrées valent faux')
    end do
    do i = 1, N_OUT
      call check(.not. image%output(i), 'après init, les sorties valent faux')
    end do
  end subroutine test_init

  subroutine test_input_seen_at_next_read()
    type(io_image_t) :: image
    integer :: status

    call setup(image)

    ! L'entrée 2 passe à vrai sur le matériel. En C, les voies partent de zéro.
    call check(hal_null_set_input(1_c_int, .true._c_bool) == HAL_OK, &
      'le test fixe l''entrée 2 du matériel')
    call check(.not. image%input(2), 'un changement du matériel n''est pas vu avant la lecture')

    call image%read_inputs(status)
    call check(status == IO_OK, 'la lecture du matériel réussit')
    call check(image%input(2), 'après la lecture, l''entrée 2 vaut vrai')
    call check(.not. image%input(1), 'après la lecture, l''entrée 1 vaut toujours faux')

    ! L'entrée 2 retombe en cours de tour
    call check(hal_null_set_input(1_c_int, .false._c_bool) == HAL_OK, &
      'le test remet l''entrée 2 du matériel à faux')
    call check(image%input(2), 'en cours de tour, l''image garde l''ancienne valeur')

    call image%read_inputs(status)
    call check(.not. image%input(2), 'au tour suivant, le changement est vu')

    call hal_shutdown()
  end subroutine test_input_seen_at_next_read

  subroutine test_output_applied_at_write()
    type(io_image_t) :: image
    integer :: status

    call setup(image)

    call image%set_output(1, .true., status)
    call check(status == IO_OK, 'écrire une sortie dans l''image réussit')
    call image%set_output(3, .true., status)
    call check(image%output(1), 'la sortie 1 se relit dans l''image')
    call check(hal_null_get_output(0_c_int) == 0_c_int, &
      'avant l''écriture, le matériel n''a pas changé')

    call image%write_outputs(status)
    call check(status == IO_OK, 'l''écriture du matériel réussit')
    call check(hal_null_get_output(0_c_int) == 1_c_int, 'après l''écriture, la sortie 1 est à 1')
    call check(hal_null_get_output(1_c_int) == 0_c_int, 'après l''écriture, la sortie 2 est à 0')
    call check(hal_null_get_output(2_c_int) == 1_c_int, 'après l''écriture, la sortie 3 est à 1')

    call hal_shutdown()
  end subroutine test_output_applied_at_write

  subroutine test_index_bounds()
    type(io_image_t) :: image
    integer :: status
    logical :: value

    call setup(image)

    value = image%input(0, status)
    call check(status == IO_ERR_INDEX, 'l''entrée 0 est refusée')
    value = image%input(N_IN + 1, status)
    call check(status == IO_ERR_INDEX, 'une entrée au-delà de la dernière est refusée')
    call check(.not. value, 'une lecture refusée rend faux')
    value = image%output(N_OUT + 1, status)
    call check(status == IO_ERR_INDEX, 'une sortie au-delà de la dernière est refusée')
    call image%set_output(0, .true., status)
    call check(status == IO_ERR_INDEX, 'écrire la sortie 0 est refusé')
    call image%set_output(N_OUT + 1, .true., status)
    call check(status == IO_ERR_INDEX, 'écrire au-delà de la dernière sortie est refusé')

    call hal_shutdown()
  end subroutine test_index_bounds

  subroutine test_hardware_failure()
    type(io_image_t) :: image
    integer :: status

    call setup(image)
    call check(hal_null_set_input(0_c_int, .true._c_bool) == HAL_OK, &
      'le test fixe l''entrée 1 du matériel')
    call image%read_inputs(status)
    call check(image%input(1), 'l''entrée 1 vaut vrai')

    ! Le matériel est arrêté : il refuse toute opération
    call hal_shutdown()

    call image%read_inputs(status)
    call check(status == IO_ERR_HAL, 'un refus du matériel à la lecture est signalé')
    call check(image%input(1), 'après un refus, l''image garde ses valeurs')
    call image%write_outputs(status)
    call check(status == IO_ERR_HAL, 'un refus du matériel à l''écriture est signalé')
  end subroutine test_hardware_failure

  subroutine test_memory_bits()
    type(io_image_t) :: image
    integer :: i, status

    call check(.not. image%memory_bit(1, status), 'avant init, un bit de mémoire vaut faux')
    call check(status == IO_ERR_NOT_READY, 'avant init, lire un bit de mémoire est refusé')
    call check(image%memory_count() == 0, 'avant init, il n''y a aucun bit de mémoire')

    call setup(image)
    call check(image%memory_count() == N_MEM, 'le nombre de bits de mémoire est le bon')
    call check(image%retain_count() == 0, 'après init, aucun bit n''est rémanent')
    do i = 1, N_MEM
      call check(.not. image%memory_bit(i), 'après init, les bits de mémoire valent faux')
      call check(.not. image%is_retain(i), 'après init, les bits sont ordinaires')
    end do

    call image%set_memory_bit(3, .true., status)
    call check(status == IO_OK, 'écrire un bit de mémoire réussit')
    call check(image%memory_bit(3), 'le bit écrit est relu à vrai')
    call check(.not. image%memory_bit(2) .and. .not. image%memory_bit(4), &
      'les bits voisins ne changent pas')
    call image%set_memory_bit(3, .false.)
    call check(.not. image%memory_bit(3), 'le bit remis à faux est relu à faux')

    ! Les bits de mémoire ne touchent ni les sorties, ni le matériel
    call image%set_memory_bit(1, .true.)
    call image%write_outputs(status)
    call check(hal_null_get_output(0_c_int) == 0_c_int, &
      'un bit de mémoire n''écrit aucune sortie')
    call image%clear_outputs()
    call check(image%memory_bit(1), 'mettre les sorties à zéro ne touche pas la mémoire')
    call hal_shutdown()
  end subroutine test_memory_bits

  subroutine test_memory_bounds()
    type(io_image_t) :: image
    integer :: status

    call setup(image)
    call check(.not. image%memory_bit(0, status), 'le bit 0 vaut faux')
    call check(status == IO_ERR_INDEX, 'lire le bit de mémoire 0 est refusé')
    call check(.not. image%memory_bit(N_MEM + 1, status), 'un bit trop grand vaut faux')
    call check(status == IO_ERR_INDEX, 'lire un bit de mémoire trop grand est refusé')
    call image%set_memory_bit(0, .true., status)
    call check(status == IO_ERR_INDEX, 'écrire le bit de mémoire 0 est refusé')
    call image%set_memory_bit(N_MEM + 1, .true., status)
    call check(status == IO_ERR_INDEX, 'écrire un bit de mémoire trop grand est refusé')
    call image%set_retain(0, .true., status)
    call check(status == IO_ERR_INDEX, 'rendre rémanent le bit 0 est refusé')
    call image%set_retain(N_MEM + 1, .true., status)
    call check(status == IO_ERR_INDEX, 'rendre rémanent un bit trop grand est refusé')
    call check(.not. image%is_retain(N_MEM + 1, status), 'un bit trop grand n''est pas rémanent')
    call check(status == IO_ERR_INDEX, 'interroger un bit trop grand est refusé')
    call hal_shutdown()
  end subroutine test_memory_bounds

  subroutine test_resets()
    type(io_image_t) :: image
    integer :: status

    call setup(image)
    ! Le bit 1 est ordinaire, le bit 2 est rémanent. Les deux valent vrai.
    call image%set_retain(2, .true., status)
    call check(status == IO_OK, 'rendre un bit rémanent réussit')
    call check(image%is_retain(2) .and. image%retain_count() == 1, 'le bit 2 est rémanent')
    call image%set_memory_bit(1, .true.)
    call image%set_memory_bit(2, .true.)

    call image%reset_warm()
    call check(.not. image%memory_bit(1), 'à chaud, le bit ordinaire revient à faux')
    call check(image%memory_bit(2), 'à chaud, le bit rémanent garde sa valeur')

    call image%set_memory_bit(1, .true.)
    call image%reset_cold()
    call check(.not. image%memory_bit(1), 'à froid, le bit ordinaire revient à faux')
    call check(.not. image%memory_bit(2), 'à froid, le bit rémanent revient à faux')
    call check(image%is_retain(2), 'à froid, le bit 2 reste déclaré rémanent')

    call image%set_memory_bit(2, .true.)
    call image%set_retain(2, .false.)
    call check(image%memory_bit(2), 'rendre un bit ordinaire ne change pas sa valeur')
    call image%reset_warm()
    call check(.not. image%memory_bit(2), 'redevenu ordinaire, le bit 2 revient à faux à chaud')
    call hal_shutdown()
  end subroutine test_resets

  subroutine test_retained_exchange()
    type(io_image_t) :: image
    logical :: values(N_MEM + N_LOC), short_values(N_MEM)
    integer :: status

    call setup(image)
    call image%set_retain(2, .true.)
    call image%set_retain(5, .true.)
    call image%set_memory_bit(1, .true.)
    call image%set_memory_bit(2, .true.)

    call image%get_retained(values, status)
    call check(status == IO_OK, 'lire les valeurs à enregistrer réussit')
    call check(values(2), 'la valeur d''un bit rémanent à vrai est rendue')
    call check(.not. values(1), 'un bit ordinaire est rendu à faux')
    call check(.not. values(5), 'un bit rémanent à faux est rendu à faux')
    call image%get_retained(short_values, status)
    call check(status == IO_ERR_ARGUMENT, 'un tableau de mauvaise taille est refusé')

    ! Relecture : seuls les bits rémanents reçoivent les valeurs enregistrées
    values = .true.
    call image%set_memory_bit(1, .false.)
    call image%set_memory_bit(2, .false.)
    call image%restore_retained(values, status)
    call check(status == IO_OK, 'remettre les valeurs enregistrées réussit')
    call check(image%memory_bit(2) .and. image%memory_bit(5), &
      'les bits rémanents retrouvent leur valeur')
    call check(.not. image%memory_bit(1) .and. .not. image%memory_bit(3), &
      'les bits ordinaires ne sont pas touchés')
    call image%restore_retained(short_values, status)
    call check(status == IO_ERR_ARGUMENT, 'relire un tableau de mauvaise taille est refusé')
    call hal_shutdown()
  end subroutine test_retained_exchange

  subroutine test_local_bits()
    type(io_image_t) :: image
    logical :: values(N_MEM + N_LOC)
    integer :: i, status

    call check(image%local_count() == 0, 'avant init, la zone locale est vide')
    call setup(image)
    call check(image%local_count() == N_LOC, 'le nombre de bits locaux est le bon')
    call check(image%retained_size() == N_MEM + N_LOC, &
      'les deux zones sont enregistrées ensemble')
    do i = 1, N_LOC
      call check(.not. image%local_bit(i), 'après init, les bits locaux valent faux')
      call check(.not. image%is_local_retain(i), 'après init, les bits locaux sont ordinaires')
    end do

    ! Les deux zones sont séparées : même numéro, bits différents
    call image%set_local_bit(2, .true., status)
    call check(status == IO_OK, 'écrire un bit local réussit')
    call check(image%local_bit(2), 'le bit local écrit est relu à vrai')
    call check(.not. image%memory_bit(2), 'le bit de mémoire de même numéro ne change pas')
    call image%set_memory_bit(3, .true.)
    call check(.not. image%local_bit(3), 'le bit local de même numéro ne change pas')
    call check(.not. image%memory_bit(N_MEM), &
      'le dernier bit de mémoire n''est pas touché par la zone locale')

    call check(.not. image%local_bit(0, status), 'le bit local 0 vaut faux')
    call check(status == IO_ERR_INDEX, 'lire le bit local 0 est refusé')
    call image%set_local_bit(N_LOC + 1, .true., status)
    call check(status == IO_ERR_INDEX, 'écrire un bit local trop grand est refusé')
    call image%set_local_retain(N_LOC + 1, .true., status)
    call check(status == IO_ERR_INDEX, 'rendre rémanent un bit local trop grand est refusé')
    call image%set_local_initial(0, .true., status)
    call check(status == IO_ERR_INDEX, 'fixer la valeur initiale du bit local 0 est refusé')

    ! Rémanence et réinitialisations valent aussi pour la zone locale
    call image%set_local_retain(2, .true., status)
    call check(status == IO_OK .and. image%is_local_retain(2), 'le bit local 2 est rémanent')
    call check(.not. image%is_retain(2), 'le bit de mémoire 2 reste ordinaire')
    call image%set_local_bit(1, .true.)
    call image%get_retained(values, status)
    call check(values(N_MEM + 2) .and. .not. values(N_MEM + 1), &
      'seul le bit local rémanent est à enregistrer')
    call image%reset_warm()
    call check(image%local_bit(2), 'à chaud, le bit local rémanent garde sa valeur')
    call check(.not. image%local_bit(1), 'à chaud, le bit local ordinaire revient à faux')
    call image%reset_cold()
    call check(.not. image%local_bit(2), 'à froid, le bit local rémanent revient à faux')
    call hal_shutdown()
  end subroutine test_local_bits

  subroutine test_initial_values()
    type(io_image_t) :: image
    integer :: status

    call setup(image)
    call image%set_memory_initial(1, .true., status)
    call check(status == IO_OK, 'fixer une valeur initiale réussit')
    call image%set_local_initial(1, .true., status)
    call check(status == IO_OK, 'fixer une valeur initiale locale réussit')
    call check(.not. image%memory_bit(1) .and. .not. image%local_bit(1), &
      'fixer une valeur initiale ne change pas la valeur')
    call image%set_memory_initial(0, .true., status)
    call check(status == IO_ERR_INDEX, 'fixer la valeur initiale du bit 0 est refusé')

    call image%reset_cold()
    call check(image%memory_bit(1) .and. image%local_bit(1), &
      'à froid, les bits prennent leur valeur initiale')
    call check(.not. image%memory_bit(2), 'à froid, un bit sans valeur initiale vaut faux')

    ! À chaud : l'ordinaire reprend sa valeur initiale, le rémanent garde la sienne
    call image%set_retain(1, .true.)
    call image%set_memory_bit(1, .false.)
    call image%set_local_bit(1, .false.)
    call image%reset_warm()
    call check(.not. image%memory_bit(1), 'à chaud, le bit rémanent garde sa valeur')
    call check(image%local_bit(1), 'à chaud, le bit ordinaire reprend sa valeur initiale')
    call image%reset_cold()
    call check(image%memory_bit(1), 'à froid, le bit rémanent reprend sa valeur initiale')
    call hal_shutdown()
  end subroutine test_initial_values

end program test_io_image
