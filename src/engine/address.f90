!> Analyse des adresses directes, comme %IX0.7.
!>
!> Une adresse s'écrit : % puis la zone (I, Q ou M), puis la taille (X),
!> puis le numéro de l'octet, un point, et le numéro du bit (0 à 7).
!> Seules les adresses de bit sont acceptées, et le X est obligatoire.
!> La casse est ignorée, ainsi que les espaces avant et après l'adresse.
!>
!> Chaque erreur rend un code et un message en anglais.
module api314_address
  use, intrinsic :: iso_fortran_env, only: int32
  use api314_config, only: config_t
  implicit none
  private

  public :: address_t
  public :: parse_address, address_to_channel, channel_to_address
  public :: AREA_INPUT, AREA_OUTPUT, AREA_MEMORY
  public :: ADDR_OK, ADDR_ERR_EMPTY, ADDR_ERR_PERCENT, ADDR_ERR_AREA
  public :: ADDR_ERR_SIZE_MISSING, ADDR_ERR_SIZE_UNSUPPORTED, ADDR_ERR_BYTE
  public :: ADDR_ERR_SEPARATOR, ADDR_ERR_BIT, ADDR_ERR_TRAILING
  public :: ADDR_ERR_RANGE, ADDR_ERR_ARGUMENT
  public :: ADDRESS_BYTE_MAX, ADDRESS_TEXT_LEN

  ! Zones
  integer, parameter :: AREA_INPUT = 1
  integer, parameter :: AREA_OUTPUT = 2
  integer, parameter :: AREA_MEMORY = 3

  ! Codes de retour
  integer, parameter :: ADDR_OK = 0
  integer, parameter :: ADDR_ERR_EMPTY = 1
  integer, parameter :: ADDR_ERR_PERCENT = 2
  integer, parameter :: ADDR_ERR_AREA = 3
  integer, parameter :: ADDR_ERR_SIZE_MISSING = 4
  integer, parameter :: ADDR_ERR_SIZE_UNSUPPORTED = 5
  integer, parameter :: ADDR_ERR_BYTE = 6
  integer, parameter :: ADDR_ERR_SEPARATOR = 7
  integer, parameter :: ADDR_ERR_BIT = 8
  integer, parameter :: ADDR_ERR_TRAILING = 9
  integer, parameter :: ADDR_ERR_RANGE = 10
  integer, parameter :: ADDR_ERR_ARGUMENT = 11

  ! Plus grand numéro d'octet accepté à l'écriture d'une adresse
  integer(int32), parameter :: ADDRESS_BYTE_MAX = 65535_int32

  ! Longueur suffisante pour le texte de toute adresse : %IX65535.7
  integer, parameter :: ADDRESS_TEXT_LEN = 10

  ! Lettres des zones, dans l'ordre des constantes AREA_
  character(len=*), parameter :: AREA_LETTERS = 'IQM'

  !> Une adresse de bit, une fois analysée.
  type :: address_t
    !> Zone : AREA_INPUT, AREA_OUTPUT ou AREA_MEMORY
    integer :: area = 0
    !> Numéro de l'octet, à partir de 0
    integer(int32) :: byte = 0_int32
    !> Numéro du bit dans l'octet, de 0 à 7
    integer(int32) :: bit = 0_int32
  end type address_t

contains

  !> Analyse le texte d'une adresse.
  !> En cas d'erreur, status est différent de ADDR_OK et message dit pourquoi.
  subroutine parse_address(text, address, status, message)
    character(len=*), intent(in) :: text
    type(address_t), intent(out) :: address
    integer, intent(out) :: status
    character(len=*), intent(out) :: message

    character(len=:), allocatable :: s
    character(len=1) :: c
    integer :: n, pos, n_digits
    integer(int32) :: byte

    status = ADDR_OK
    message = ''
    s = trim(adjustl(text))
    n = len(s)

    if (n == 0) then
      call fail(ADDR_ERR_EMPTY, 'address is empty', status, message)
      return
    end if

    if (s(1:1) /= '%') then
      call fail(ADDR_ERR_PERCENT, '"' // s // '": an address must start with %', &
        status, message)
      return
    end if

    ! La zone
    c = ' '
    if (n >= 2) c = to_upper(s(2:2))
    address%area = index(AREA_LETTERS, c)
    if (address%area == 0) then
      call fail(ADDR_ERR_AREA, '"' // s // '": area must be I, Q or M', status, message)
      return
    end if

    ! La taille : seul X est accepté, et il est obligatoire
    c = ' '
    if (n >= 3) c = to_upper(s(3:3))
    if (index('BWDL', c) > 0) then
      call fail(ADDR_ERR_SIZE_UNSUPPORTED, '"' // s // &
        '": only bit addresses (size X) are supported', status, message)
      return
    else if (c /= 'X') then
      call fail(ADDR_ERR_SIZE_MISSING, '"' // s // &
        '": size prefix X is required after the area', status, message)
      return
    end if

    ! Le numéro de l'octet
    pos = 4
    n_digits = 0
    byte = 0_int32
    do while (pos <= n)
      if (.not. is_digit(s(pos:pos))) exit
      byte = byte * 10_int32 + digit_value(s(pos:pos))
      n_digits = n_digits + 1
      pos = pos + 1
      if (byte > ADDRESS_BYTE_MAX) then
        write(message, '(a,a,a,i0)') '"', s, '": byte number must not exceed ', &
          ADDRESS_BYTE_MAX
        status = ADDR_ERR_BYTE
        return
      end if
    end do
    if (n_digits == 0) then
      call fail(ADDR_ERR_BYTE, '"' // s // '": byte number is missing', status, message)
      return
    end if
    address%byte = byte

    ! Le point
    if (pos > n) then
      call fail(ADDR_ERR_SEPARATOR, '"' // s // &
        '": a dot and a bit number are expected after the byte number', status, message)
      return
    end if
    if (s(pos:pos) /= '.') then
      call fail(ADDR_ERR_SEPARATOR, '"' // s // &
        '": a dot is expected after the byte number', status, message)
      return
    end if
    pos = pos + 1

    ! Le numéro du bit : un seul chiffre, de 0 à 7
    if (pos > n) then
      call fail(ADDR_ERR_BIT, '"' // s // '": bit number is missing', status, message)
      return
    end if
    if (.not. is_digit(s(pos:pos))) then
      call fail(ADDR_ERR_BIT, '"' // s // '": bit number must be between 0 and 7', &
        status, message)
      return
    end if
    address%bit = digit_value(s(pos:pos))
    pos = pos + 1
    if (pos <= n) then
      if (is_digit(s(pos:pos))) then
        call fail(ADDR_ERR_BIT, '"' // s // '": bit number must be between 0 and 7', &
          status, message)
        return
      end if
    end if
    if (address%bit > 7_int32) then
      call fail(ADDR_ERR_BIT, '"' // s // '": bit number must be between 0 and 7', &
        status, message)
      return
    end if

    ! Rien ne doit suivre
    if (pos <= n) then
      call fail(ADDR_ERR_TRAILING, '"' // s // &
        '": unexpected characters after the bit number', status, message)
      return
    end if
  end subroutine parse_address

  !> Rend le numéro de voie d'une adresse, à partir de 1,
  !> et contrôle que cette voie existe dans l'automate.
  subroutine address_to_channel(address, config, channel, status, message)
    type(address_t), intent(in) :: address
    type(config_t), intent(in) :: config
    integer, intent(out) :: channel
    integer, intent(out) :: status
    character(len=*), intent(out) :: message

    integer(int32) :: count
    character(len=ADDRESS_TEXT_LEN) :: text

    channel = 0
    status = ADDR_OK
    message = ''

    select case (address%area)
    case (AREA_INPUT)
      count = config%n_inputs
    case (AREA_OUTPUT)
      count = config%n_outputs
    case (AREA_MEMORY)
      count = config%n_memory_bits
    case default
      call fail(ADDR_ERR_ARGUMENT, 'unknown area', status, message)
      return
    end select

    if (address%byte < 0_int32 .or. address%byte > ADDRESS_BYTE_MAX &
        .or. address%bit < 0_int32 .or. address%bit > 7_int32) then
      call fail(ADDR_ERR_ARGUMENT, 'byte or bit number out of bounds', status, message)
      return
    end if

    channel = int(address%byte) * 8 + int(address%bit) + 1

    if (channel > count) then
      text = format_address(address)
      write(message, '(a,a,i0,a,i0,a,a)') trim(text), ' is channel ', channel, &
        ', but the PLC has only ', count, ' ', area_name(address%area)
      status = ADDR_ERR_RANGE
      channel = 0
    end if
  end subroutine address_to_channel

  !> Rend le texte de l'adresse d'une voie, numérotée à partir de 1.
  subroutine channel_to_address(area, channel, text, status, message)
    integer, intent(in) :: area
    integer, intent(in) :: channel
    character(len=*), intent(out) :: text
    integer, intent(out) :: status
    character(len=*), intent(out) :: message

    type(address_t) :: address

    text = ''
    status = ADDR_OK
    message = ''

    if (area < AREA_INPUT .or. area > AREA_MEMORY) then
      call fail(ADDR_ERR_ARGUMENT, 'unknown area', status, message)
      return
    end if
    if (channel < 1 .or. channel > (int(ADDRESS_BYTE_MAX) + 1) * 8) then
      write(message, '(a,i0,a,i0)') 'channel ', channel, &
        ' is out of bounds: it must be between 1 and ', (int(ADDRESS_BYTE_MAX) + 1) * 8
      status = ADDR_ERR_ARGUMENT
      return
    end if
    if (len(text) < ADDRESS_TEXT_LEN) then
      call fail(ADDR_ERR_ARGUMENT, 'text is too short to hold an address', &
        status, message)
      return
    end if

    address%area = area
    address%byte = int((channel - 1) / 8, int32)
    address%bit = int(mod(channel - 1, 8), int32)
    text = format_address(address)
  end subroutine channel_to_address

  !> Écrit une adresse valide en texte.
  function format_address(address) result(text)
    type(address_t), intent(in) :: address
    character(len=ADDRESS_TEXT_LEN) :: text

    write(text, '(a,a,a,i0,a,i0)') '%', AREA_LETTERS(address%area:address%area), &
      'X', address%byte, '.', address%bit
  end function format_address

  !> Rend le nom d'une zone, pour les messages.
  function area_name(area) result(name)
    integer, intent(in) :: area
    character(len=:), allocatable :: name

    select case (area)
    case (AREA_INPUT)
      name = 'inputs'
    case (AREA_OUTPUT)
      name = 'outputs'
    case default
      name = 'memory bits'
    end select
  end function area_name

  !> Range un code d'erreur et son message.
  subroutine fail(code, text, status, message)
    integer, intent(in) :: code
    character(len=*), intent(in) :: text
    integer, intent(out) :: status
    character(len=*), intent(out) :: message

    status = code
    message = text
  end subroutine fail

  !> Dit si un caractère est un chiffre.
  pure function is_digit(c) result(answer)
    character(len=1), intent(in) :: c
    logical :: answer

    answer = c >= '0' .and. c <= '9'
  end function is_digit

  !> Rend la valeur d'un chiffre.
  pure function digit_value(c) result(value)
    character(len=1), intent(in) :: c
    integer(int32) :: value

    value = int(iachar(c) - iachar('0'), int32)
  end function digit_value

  !> Rend la majuscule d'une lettre, et tout autre caractère inchangé.
  pure function to_upper(c) result(upper)
    character(len=1), intent(in) :: c
    character(len=1) :: upper

    if (c >= 'a' .and. c <= 'z') then
      upper = achar(iachar(c) - iachar('a') + iachar('A'))
    else
      upper = c
    end if
  end function to_upper

end module api314_address
