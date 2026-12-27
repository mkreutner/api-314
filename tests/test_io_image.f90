!> Tests de l'image mémoire des entrées et des sorties.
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

  call test_not_ready()
  call test_init()
  call test_input_seen_at_next_read()
  call test_output_applied_at_write()
  call test_index_bounds()
  call test_hardware_failure()

  write(output_unit, '(a)') 'test_io_image : 6 tests réussis'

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
    call image%init(N_IN, N_OUT, status)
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

    call image%init(-1, N_OUT, status)
    call check(status == IO_ERR_ARGUMENT, 'un nombre d''entrées négatif est refusé')
    call image%init(N_IN, -1, status)
    call check(status == IO_ERR_ARGUMENT, 'un nombre de sorties négatif est refusé')

    call image%init(N_IN, N_OUT, status)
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

end program test_io_image
