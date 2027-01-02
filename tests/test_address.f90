!> Tests de l'analyse des adresses.
!> Le programme s'arrête avec un code d'erreur au premier test qui échoue.
program test_address
  use, intrinsic :: iso_fortran_env, only: error_unit, output_unit
  use api314_config, only: config_t
  use api314_address
  implicit none

  ! Automate d'essai : 16 entrées, 8 sorties, 64 bits de mémoire
  type(config_t), parameter :: CONFIG = &
    config_t(scan_period_ms=10, n_inputs=16, n_outputs=8, n_memory_bits=64, n_local_bits=0)

  call test_parse_valid()
  call test_parse_case_and_spaces()
  call test_parse_empty()
  call test_parse_percent()
  call test_parse_area()
  call test_parse_size_missing()
  call test_parse_size_unsupported()
  call test_parse_byte()
  call test_parse_separator()
  call test_parse_bit()
  call test_parse_trailing()
  call test_to_channel()
  call test_to_channel_out_of_range()
  call test_to_address()
  call test_to_address_refused()
  call test_round_trip()

  write(output_unit, '(a)') 'test_address : 16 tests réussis'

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

  !> Analyse un texte et rend le code de retour.
  !> Contrôle au passage qu'une erreur vient toujours avec un message.
  function parse(text, address) result(status)
    character(len=*), intent(in) :: text
    type(address_t), intent(out) :: address
    integer :: status
    character(len=128) :: message

    call parse_address(text, address, status, message)
    call check((status == ADDR_OK) .eqv. (len_trim(message) == 0), &
      'un message accompagne chaque erreur, et seulement les erreurs : ' // text)
  end function parse

  subroutine test_parse_valid()
    type(address_t) :: a

    call check(parse('%IX1.3', a) == ADDR_OK, '%IX1.3 est acceptée')
    call check(a%area == AREA_INPUT .and. a%byte == 1 .and. a%bit == 3, &
      '%IX1.3 : entrées, octet 1, bit 3')
    call check(parse('%QX0.0', a) == ADDR_OK, '%QX0.0 est acceptée')
    call check(a%area == AREA_OUTPUT .and. a%byte == 0 .and. a%bit == 0, &
      '%QX0.0 : sorties, octet 0, bit 0')
    call check(parse('%MX12.7', a) == ADDR_OK, '%MX12.7 est acceptée')
    call check(a%area == AREA_MEMORY .and. a%byte == 12 .and. a%bit == 7, &
      '%MX12.7 : mémoire, octet 12, bit 7')
    call check(parse('%IX007.1', a) == ADDR_OK, 'les zéros en tête sont acceptés')
    call check(a%byte == 7, '%IX007.1 : octet 7')
  end subroutine test_parse_valid

  subroutine test_parse_case_and_spaces()
    type(address_t) :: a

    call check(parse('%ix0.7', a) == ADDR_OK, 'les minuscules sont acceptées')
    call check(a%area == AREA_INPUT .and. a%bit == 7, '%ix0.7 : entrées, bit 7')
    call check(parse('%qX2.1', a) == ADDR_OK, 'la casse mélangée est acceptée')
    call check(parse('   %MX0.5   ', a) == ADDR_OK, &
      'les espaces avant et après sont ignorés')
    call check(a%area == AREA_MEMORY .and. a%bit == 5, 'avec espaces : mémoire, bit 5')
    call check(parse('%IX 0.7', a) /= ADDR_OK, 'un espace au milieu est refusé')
    call check(parse('%IX0. 7', a) /= ADDR_OK, 'un espace avant le bit est refusé')
  end subroutine test_parse_case_and_spaces

  subroutine test_parse_empty()
    type(address_t) :: a

    call check(parse('', a) == ADDR_ERR_EMPTY, 'un texte vide est refusé')
    call check(parse('    ', a) == ADDR_ERR_EMPTY, 'un texte d''espaces est refusé')
  end subroutine test_parse_empty

  subroutine test_parse_percent()
    type(address_t) :: a

    call check(parse('IX0.7', a) == ADDR_ERR_PERCENT, 'sans % : refusée')
    call check(parse('I0,07', a) == ADDR_ERR_PERCENT, 'l''écriture du TSX-17 est refusée')
  end subroutine test_parse_percent

  subroutine test_parse_area()
    type(address_t) :: a

    call check(parse('%', a) == ADDR_ERR_AREA, '% seul : zone manquante')
    call check(parse('%ZX0.0', a) == ADDR_ERR_AREA, 'zone Z : refusée')
    call check(parse('%0.0', a) == ADDR_ERR_AREA, 'sans zone : refusée')
  end subroutine test_parse_area

  subroutine test_parse_size_missing()
    type(address_t) :: a

    call check(parse('%I0.7', a) == ADDR_ERR_SIZE_MISSING, &
      '%I0.7, sans X : refusée')
    call check(parse('%I', a) == ADDR_ERR_SIZE_MISSING, '%I seul : X manquant')
  end subroutine test_parse_size_missing

  subroutine test_parse_size_unsupported()
    type(address_t) :: a

    call check(parse('%IW2', a) == ADDR_ERR_SIZE_UNSUPPORTED, '%IW2 : mot non géré')
    call check(parse('%QB0', a) == ADDR_ERR_SIZE_UNSUPPORTED, '%QB0 : octet non géré')
    call check(parse('%MD4', a) == ADDR_ERR_SIZE_UNSUPPORTED, '%MD4 : double mot non géré')
    call check(parse('%ml1', a) == ADDR_ERR_SIZE_UNSUPPORTED, '%ml1 : mot long non géré')
  end subroutine test_parse_size_unsupported

  subroutine test_parse_byte()
    type(address_t) :: a

    call check(parse('%IX', a) == ADDR_ERR_BYTE, '%IX : octet manquant')
    call check(parse('%IX.3', a) == ADDR_ERR_BYTE, '%IX.3 : octet manquant')
    call check(parse('%IXa.3', a) == ADDR_ERR_BYTE, '%IXa.3 : octet non numérique')
    call check(parse('%IX65535.0', a) == ADDR_OK, 'octet 65535 : accepté')
    call check(parse('%IX65536.0', a) == ADDR_ERR_BYTE, 'octet 65536 : refusé')
    call check(parse('%IX99999999999999999999.0', a) == ADDR_ERR_BYTE, &
      'un octet démesuré est refusé sans débordement')
  end subroutine test_parse_byte

  subroutine test_parse_separator()
    type(address_t) :: a

    call check(parse('%IX0', a) == ADDR_ERR_SEPARATOR, '%IX0 : point et bit manquants')
    call check(parse('%IX0,7', a) == ADDR_ERR_SEPARATOR, '%IX0,7 : virgule refusée')
    call check(parse('%IX0-7', a) == ADDR_ERR_SEPARATOR, '%IX0-7 : tiret refusé')
  end subroutine test_parse_separator

  subroutine test_parse_bit()
    type(address_t) :: a

    call check(parse('%IX0.', a) == ADDR_ERR_BIT, '%IX0. : bit manquant')
    call check(parse('%IX0.8', a) == ADDR_ERR_BIT, '%IX0.8 : bit 8 refusé')
    call check(parse('%IX0.9', a) == ADDR_ERR_BIT, '%IX0.9 : bit 9 refusé')
    call check(parse('%IX0.10', a) == ADDR_ERR_BIT, '%IX0.10 : bit 10 refusé')
    call check(parse('%IX0.07', a) == ADDR_ERR_BIT, '%IX0.07 : deux chiffres refusés')
    call check(parse('%IX0.x', a) == ADDR_ERR_BIT, '%IX0.x : bit non numérique')
  end subroutine test_parse_bit

  subroutine test_parse_trailing()
    type(address_t) :: a

    call check(parse('%IX0.7;', a) == ADDR_ERR_TRAILING, '%IX0.7; : reste refusé')
    call check(parse('%IX0.7.1', a) == ADDR_ERR_TRAILING, '%IX0.7.1 : reste refusé')
  end subroutine test_parse_trailing

  subroutine test_to_channel()
    type(address_t) :: a
    integer :: channel, status
    character(len=128) :: message

    call check(parse('%IX0.0', a) == ADDR_OK, '%IX0.0 est acceptée')
    call address_to_channel(a, CONFIG, channel, status, message)
    call check(status == ADDR_OK .and. channel == 1, '%IX0.0 est la voie 1')

    call check(parse('%IX1.3', a) == ADDR_OK, '%IX1.3 est acceptée')
    call address_to_channel(a, CONFIG, channel, status, message)
    call check(status == ADDR_OK .and. channel == 12, '%IX1.3 est la voie 12')

    call check(parse('%IX1.7', a) == ADDR_OK, '%IX1.7 est acceptée')
    call address_to_channel(a, CONFIG, channel, status, message)
    call check(status == ADDR_OK .and. channel == 16, '%IX1.7 est la dernière entrée')

    call check(parse('%QX0.7', a) == ADDR_OK, '%QX0.7 est acceptée')
    call address_to_channel(a, CONFIG, channel, status, message)
    call check(status == ADDR_OK .and. channel == 8, '%QX0.7 est la dernière sortie')

    call check(parse('%MX7.7', a) == ADDR_OK, '%MX7.7 est acceptée')
    call address_to_channel(a, CONFIG, channel, status, message)
    call check(status == ADDR_OK .and. channel == 64, '%MX7.7 est le dernier bit de mémoire')
  end subroutine test_to_channel

  subroutine test_to_channel_out_of_range()
    type(address_t) :: a
    integer :: channel, status
    character(len=128) :: message

    call check(parse('%IX2.0', a) == ADDR_OK, '%IX2.0 est bien écrite')
    call address_to_channel(a, CONFIG, channel, status, message)
    call check(status == ADDR_ERR_RANGE, '%IX2.0 est refusée avec 16 entrées')
    call check(channel == 0, 'une adresse refusée rend la voie 0')
    call check(len_trim(message) > 0, 'une adresse hors bornes donne un message')

    call check(parse('%QX5.0', a) == ADDR_OK, '%QX5.0 est bien écrite')
    call address_to_channel(a, CONFIG, channel, status, message)
    call check(status == ADDR_ERR_RANGE, '%QX5.0 est refusée avec 8 sorties')

    call check(parse('%MX8.0', a) == ADDR_OK, '%MX8.0 est bien écrite')
    call address_to_channel(a, CONFIG, channel, status, message)
    call check(status == ADDR_ERR_RANGE, '%MX8.0 est refusée avec 64 bits de mémoire')

    a = address_t(area=9, byte=0, bit=0)
    call address_to_channel(a, CONFIG, channel, status, message)
    call check(status == ADDR_ERR_ARGUMENT, 'une zone inconnue est refusée')

    a = address_t(area=AREA_INPUT, byte=0, bit=8)
    call address_to_channel(a, CONFIG, channel, status, message)
    call check(status == ADDR_ERR_ARGUMENT, 'un bit 8 fabriqué à la main est refusé')
  end subroutine test_to_channel_out_of_range

  subroutine test_to_address()
    character(len=ADDRESS_TEXT_LEN) :: text
    integer :: status
    character(len=128) :: message

    call channel_to_address(AREA_INPUT, 1, text, status, message)
    call check(status == ADDR_OK .and. text == '%IX0.0', 'l''entrée 1 est %IX0.0')
    call channel_to_address(AREA_INPUT, 12, text, status, message)
    call check(status == ADDR_OK .and. text == '%IX1.3', 'l''entrée 12 est %IX1.3')
    call channel_to_address(AREA_OUTPUT, 8, text, status, message)
    call check(status == ADDR_OK .and. text == '%QX0.7', 'la sortie 8 est %QX0.7')
    call channel_to_address(AREA_MEMORY, 9, text, status, message)
    call check(status == ADDR_OK .and. text == '%MX1.0', 'le bit de mémoire 9 est %MX1.0')
    call channel_to_address(AREA_MEMORY, 524288, text, status, message)
    call check(status == ADDR_OK .and. text == '%MX65535.7', &
      'la plus grande voie est %MX65535.7')
  end subroutine test_to_address

  subroutine test_to_address_refused()
    character(len=ADDRESS_TEXT_LEN) :: text
    character(len=4) :: short_text
    integer :: status
    character(len=128) :: message

    call channel_to_address(AREA_INPUT, 0, text, status, message)
    call check(status == ADDR_ERR_ARGUMENT, 'la voie 0 est refusée')
    call check(len_trim(message) > 0, 'la voie 0 donne un message')
    call channel_to_address(AREA_INPUT, -3, text, status, message)
    call check(status == ADDR_ERR_ARGUMENT, 'une voie négative est refusée')
    call channel_to_address(AREA_INPUT, 524289, text, status, message)
    call check(status == ADDR_ERR_ARGUMENT, 'une voie trop grande est refusée')
    call channel_to_address(0, 1, text, status, message)
    call check(status == ADDR_ERR_ARGUMENT, 'la zone 0 est refusée')
    call channel_to_address(AREA_INPUT, 1, short_text, status, message)
    call check(status == ADDR_ERR_ARGUMENT, 'un texte trop court est refusé')
  end subroutine test_to_address_refused

  subroutine test_round_trip()
    type(address_t) :: a
    character(len=ADDRESS_TEXT_LEN) :: text
    integer :: area, channel, back, status
    character(len=128) :: message

    do area = AREA_INPUT, AREA_MEMORY
      do channel = 1, 8
        call channel_to_address(area, channel, text, status, message)
        call check(status == ADDR_OK, 'aller : la voie est écrite en texte')
        call check(parse(text, a) == ADDR_OK, 'retour : le texte est relu')
        call address_to_channel(a, CONFIG, back, status, message)
        call check(status == ADDR_OK .and. back == channel .and. a%area == area, &
          'aller et retour : on retrouve la même voie')
      end do
    end do
  end subroutine test_round_trip

end program test_address
