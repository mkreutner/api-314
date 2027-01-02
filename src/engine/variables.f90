!> Table des variables : elle donne un nom aux bits de l'automate.
!>
!> Une variable a un nom, le type booléen, et une place :
!>   - une adresse, comme %IX0.0, %QX1.3 ou %MX0.5 ;
!>   - ou aucune adresse : la table lui attribue alors un bit de la zone
!>     locale, invisible du programme.
!> Une variable de la zone %M ou de la zone locale peut avoir une valeur
!> initiale, et être rémanente.
!>
!> Les noms ignorent la casse : Feu1_Rouge et feu1_rouge sont la même
!> variable. Chaque erreur rend un code et un message en anglais.
module api314_variables
  use, intrinsic :: iso_fortran_env, only: int32, int64
  use api314_config, only: config_t
  use api314_address, only: address_t, parse_address, address_to_channel, &
    channel_to_address, ADDR_OK, AREA_INPUT, AREA_OUTPUT, AREA_MEMORY, ADDRESS_TEXT_LEN
  use api314_io_image, only: io_image_t, IO_OK
  implicit none
  private

  public :: var_table_t
  public :: VAR_AREA_LOCAL, VAR_NAME_MAX_LEN
  public :: VAR_OK, VAR_ERR_NOT_READY, VAR_ERR_NAME_EMPTY, VAR_ERR_NAME_SYNTAX
  public :: VAR_ERR_NAME_TOO_LONG, VAR_ERR_DUPLICATE, VAR_ERR_ADDRESS
  public :: VAR_ERR_ADDRESS_USED, VAR_ERR_INITIAL, VAR_ERR_RETAIN, VAR_ERR_FULL
  public :: VAR_ERR_INDEX, VAR_ERR_READ_ONLY, VAR_ERR_IMAGE

  !> Zone des variables sans adresse. Les autres zones sont celles de
  !> api314_address : AREA_INPUT, AREA_OUTPUT et AREA_MEMORY.
  integer, parameter :: VAR_AREA_LOCAL = 4

  !> Longueur maximale d'un nom de variable
  integer, parameter :: VAR_NAME_MAX_LEN = 64

  ! Codes de retour
  integer, parameter :: VAR_OK = 0
  integer, parameter :: VAR_ERR_NOT_READY = 1      ! init n'a pas été appelé
  integer, parameter :: VAR_ERR_NAME_EMPTY = 2     ! nom vide
  integer, parameter :: VAR_ERR_NAME_SYNTAX = 3    ! nom mal écrit
  integer, parameter :: VAR_ERR_NAME_TOO_LONG = 4  ! nom trop long
  integer, parameter :: VAR_ERR_DUPLICATE = 5      ! nom déjà pris
  integer, parameter :: VAR_ERR_ADDRESS = 6        ! adresse mal écrite ou hors de l'automate
  integer, parameter :: VAR_ERR_ADDRESS_USED = 7   ! adresse déjà prise par une autre variable
  integer, parameter :: VAR_ERR_INITIAL = 8        ! valeur initiale sur une entrée ou une sortie
  integer, parameter :: VAR_ERR_RETAIN = 9         ! rémanence sur une entrée ou une sortie
  integer, parameter :: VAR_ERR_FULL = 10          ! zone locale pleine
  integer, parameter :: VAR_ERR_INDEX = 11         ! numéro de variable hors des bornes
  integer, parameter :: VAR_ERR_READ_ONLY = 12     ! écriture d'une entrée
  integer, parameter :: VAR_ERR_IMAGE = 13         ! l'image mémoire a refusé l'opération

  ! Constantes de la fonction de hachage FNV-1a sur 32 bits
  integer(int64), parameter :: FNV_OFFSET = 2166136261_int64
  integer(int64), parameter :: FNV_PRIME = 16777619_int64
  integer(int64), parameter :: MASK_32_BITS = 4294967295_int64

  ! Nombre de places réservées à la création de la table
  integer, parameter :: INITIAL_CAPACITY = 16

  ! Une variable de la table
  type :: var_t
    ! Le nom, tel qu'il a été déclaré
    character(len=VAR_NAME_MAX_LEN) :: name = ''
    ! Le nom en minuscules, qui sert aux comparaisons
    character(len=VAR_NAME_MAX_LEN) :: key = ''
    ! La zone, et le numéro de voie ou de bit dans cette zone, à partir de 1
    integer :: area = 0
    integer :: channel = 0
    logical :: initial = .false.
    logical :: retain = .false.
  end type var_t

  !> Table des variables.
  type :: var_table_t
    private
    logical :: ready = .false.
    type(config_t) :: config
    type(var_t), allocatable :: vars(:)
    integer :: n_vars = 0
    ! Nombre de bits de la zone locale déjà attribués
    integer :: n_local_used = 0
  contains
    procedure :: init => table_init
    procedure :: add => table_add
    procedure :: find => table_find
    procedure :: count => table_count
    procedure :: name_of => table_name_of
    procedure :: area_of => table_area_of
    procedure :: channel_of => table_channel_of
    procedure :: address_of => table_address_of
    procedure :: initial_of => table_initial_of
    procedure :: is_retain => table_is_retain
    procedure :: signature => table_signature
    procedure :: configure_image => table_configure_image
    procedure :: get => table_get
    procedure :: set => table_set
  end type var_table_t

contains

  !> Vide la table et retient les tailles de l'automate.
  subroutine table_init(this, config)
    class(var_table_t), intent(inout) :: this
    type(config_t), intent(in) :: config

    if (allocated(this%vars)) deallocate(this%vars)
    allocate(this%vars(INITIAL_CAPACITY))
    this%config = config
    this%n_vars = 0
    this%n_local_used = 0
    this%ready = .true.
  end subroutine table_init

  !> Déclare une variable booléenne.
  !> Sans adresse, elle est rangée dans la zone locale. initial et retain
  !> valent faux s'ils sont absents.
  !> En cas d'erreur, la table ne change pas, status est différent de VAR_OK
  !> et message dit pourquoi.
  subroutine table_add(this, name, status, message, address, initial, retain)
    class(var_table_t), intent(inout) :: this
    character(len=*), intent(in) :: name
    integer, intent(out) :: status
    character(len=*), intent(out) :: message
    character(len=*), intent(in), optional :: address
    logical, intent(in), optional :: initial
    logical, intent(in), optional :: retain

    type(var_t) :: var
    type(address_t) :: parsed
    character(len=:), allocatable :: trimmed
    character(len=256) :: address_message
    character(len=ADDRESS_TEXT_LEN) :: address_text
    integer :: address_status, other, i

    status = VAR_OK
    message = ''

    if (.not. this%ready) then
      call fail(VAR_ERR_NOT_READY, 'variable table is not ready', status, message)
      return
    end if

    ! Le nom
    trimmed = trim(adjustl(name))
    call check_name(trimmed, status, message)
    if (status /= VAR_OK) return
    var%name = trimmed
    var%key = to_lower(trimmed)
    other = this%find(trimmed)
    if (other > 0) then
      call fail(VAR_ERR_DUPLICATE, '"' // trimmed // '": this name is already used', &
        status, message)
      return
    end if

    if (present(initial)) var%initial = initial
    if (present(retain)) var%retain = retain

    ! La place : une adresse, ou un bit de la zone locale
    if (present(address)) then
      call parse_address(address, parsed, address_status, address_message)
      if (address_status == ADDR_OK) then
        call address_to_channel(parsed, this%config, var%channel, address_status, &
          address_message)
      end if
      if (address_status /= ADDR_OK) then
        call fail(VAR_ERR_ADDRESS, '"' // trimmed // '": ' // trim(address_message), &
          status, message)
        return
      end if
      var%area = parsed%area

      do i = 1, this%n_vars
        if (this%vars(i)%area == var%area .and. this%vars(i)%channel == var%channel) then
          call channel_to_address(var%area, var%channel, address_text, address_status, &
            address_message)
          call fail(VAR_ERR_ADDRESS_USED, '"' // trimmed // '": address ' &
            // trim(address_text) // ' is already used by "' &
            // trim(this%vars(i)%name) // '"', status, message)
          return
        end if
      end do

      if (var%area /= AREA_MEMORY) then
        if (var%initial) then
          call fail(VAR_ERR_INITIAL, '"' // trimmed &
            // '": an input or an output cannot have an initial value', status, message)
          return
        end if
        if (var%retain) then
          call fail(VAR_ERR_RETAIN, '"' // trimmed &
            // '": an input or an output cannot be retained', status, message)
          return
        end if
      end if
    else
      if (this%n_local_used >= int(this%config%n_local_bits)) then
        call fail(VAR_ERR_FULL, '"' // trimmed &
          // '": no room left for a variable without address: increase n_local_bits', &
          status, message)
        return
      end if
      var%area = VAR_AREA_LOCAL
      var%channel = this%n_local_used + 1
    end if

    ! Tout est bon : la variable entre dans la table
    if (this%n_vars == size(this%vars)) call grow(this)
    this%n_vars = this%n_vars + 1
    this%vars(this%n_vars) = var
    if (var%area == VAR_AREA_LOCAL) this%n_local_used = this%n_local_used + 1
  end subroutine table_add

  !> Rend le numéro d'une variable d'après son nom, zéro si elle n'existe pas.
  function table_find(this, name) result(index)
    class(var_table_t), intent(in) :: this
    character(len=*), intent(in) :: name
    integer :: index
    character(len=:), allocatable :: key
    integer :: i

    index = 0
    if (.not. this%ready) return
    key = to_lower(trim(adjustl(name)))
    if (len(key) == 0 .or. len(key) > VAR_NAME_MAX_LEN) return

    do i = 1, this%n_vars
      if (trim(this%vars(i)%key) == key) then
        index = i
        return
      end if
    end do
  end function table_find

  !> Rend le nombre de variables de la table.
  pure function table_count(this) result(count)
    class(var_table_t), intent(in) :: this
    integer :: count

    count = 0
    if (this%ready) count = this%n_vars
  end function table_count

  !> Rend le nom d'une variable, tel qu'il a été déclaré. Vide si refusé.
  function table_name_of(this, index) result(name)
    class(var_table_t), intent(in) :: this
    integer, intent(in) :: index
    character(len=:), allocatable :: name

    name = ''
    if (valid_index(this, index)) name = trim(this%vars(index)%name)
  end function table_name_of

  !> Rend la zone d'une variable : AREA_INPUT, AREA_OUTPUT, AREA_MEMORY ou
  !> VAR_AREA_LOCAL. Zéro si refusé.
  function table_area_of(this, index) result(area)
    class(var_table_t), intent(in) :: this
    integer, intent(in) :: index
    integer :: area

    area = 0
    if (valid_index(this, index)) area = this%vars(index)%area
  end function table_area_of

  !> Rend le numéro de voie ou de bit d'une variable dans sa zone. Zéro si refusé.
  function table_channel_of(this, index) result(channel)
    class(var_table_t), intent(in) :: this
    integer, intent(in) :: index
    integer :: channel

    channel = 0
    if (valid_index(this, index)) channel = this%vars(index)%channel
  end function table_channel_of

  !> Rend le texte de l'adresse d'une variable. Vide pour une variable sans
  !> adresse, ou si l'appel est refusé.
  function table_address_of(this, index) result(text)
    class(var_table_t), intent(in) :: this
    integer, intent(in) :: index
    character(len=:), allocatable :: text
    character(len=ADDRESS_TEXT_LEN) :: buffer
    character(len=128) :: message
    integer :: status

    text = ''
    if (.not. valid_index(this, index)) return
    if (this%vars(index)%area == VAR_AREA_LOCAL) return
    call channel_to_address(this%vars(index)%area, this%vars(index)%channel, buffer, &
      status, message)
    if (status == ADDR_OK) text = trim(buffer)
  end function table_address_of

  !> Rend la valeur initiale d'une variable. Faux si refusé.
  function table_initial_of(this, index) result(value)
    class(var_table_t), intent(in) :: this
    integer, intent(in) :: index
    logical :: value

    value = .false.
    if (valid_index(this, index)) value = this%vars(index)%initial
  end function table_initial_of

  !> Dit si une variable est rémanente. Faux si refusé.
  function table_is_retain(this, index) result(value)
    class(var_table_t), intent(in) :: this
    integer, intent(in) :: index
    logical :: value

    value = .false.
    if (valid_index(this, index)) value = this%vars(index)%retain
  end function table_is_retain

  !> Rend la signature de la table : un nombre de 0 à 2**32 - 1 qui change
  !> dès qu'une variable change de nom, de place, de valeur initiale ou de
  !> rémanence, ou que la taille d'une zone change. Elle est enregistrée avec
  !> les bits rémanents, pour ne pas les relire avec un autre programme.
  !> Rend zéro si la table n'est pas prête.
  function table_signature(this) result(signature)
    class(var_table_t), intent(in) :: this
    integer(int64) :: signature
    integer :: i

    signature = 0_int64
    if (.not. this%ready) return

    signature = FNV_OFFSET
    call mix_integer(signature, int(this%config%n_inputs))
    call mix_integer(signature, int(this%config%n_outputs))
    call mix_integer(signature, int(this%config%n_memory_bits))
    call mix_integer(signature, int(this%config%n_local_bits))
    do i = 1, this%n_vars
      call mix_text(signature, trim(this%vars(i)%key))
      call mix_integer(signature, this%vars(i)%area)
      call mix_integer(signature, this%vars(i)%channel)
      call mix_integer(signature, merge(1, 0, this%vars(i)%initial))
      call mix_integer(signature, merge(1, 0, this%vars(i)%retain))
    end do
  end function table_signature

  !> Mêle un octet à une signature : fonction de hachage FNV-1a sur 32 bits,
  !> calculée sur 64 bits pour ne jamais déborder.
  pure subroutine mix_byte(signature, byte)
    integer(int64), intent(inout) :: signature
    integer, intent(in) :: byte

    signature = ieor(signature, int(byte, int64))
    signature = iand(signature * FNV_PRIME, MASK_32_BITS)
  end subroutine mix_byte

  !> Mêle un entier positif à une signature, octet par octet.
  pure subroutine mix_integer(signature, value)
    integer(int64), intent(inout) :: signature
    integer, intent(in) :: value
    integer :: rest, k

    rest = value
    do k = 1, 4
      call mix_byte(signature, iand(rest, 255))
      rest = ishft(rest, -8)
    end do
  end subroutine mix_integer

  !> Mêle un texte à une signature, suivi d'un octet nul qui le termine.
  pure subroutine mix_text(signature, text)
    integer(int64), intent(inout) :: signature
    character(len=*), intent(in) :: text
    integer :: k

    do k = 1, len(text)
      call mix_byte(signature, iachar(text(k:k)))
    end do
    call mix_byte(signature, 0)
  end subroutine mix_text

  !> Applique la table à l'image mémoire : valeurs initiales et drapeaux
  !> "rémanent". Les bits des zones %M et locale prennent ensuite leur valeur
  !> initiale, comme après une réinitialisation à froid.
  !> À appeler une fois toutes les variables déclarées, et avant de relire
  !> les bits rémanents.
  subroutine table_configure_image(this, image, status, message)
    class(var_table_t), intent(in) :: this
    type(io_image_t), intent(inout) :: image
    integer, intent(out) :: status
    character(len=*), intent(out) :: message
    integer :: i, io_status, io_status_2

    status = VAR_OK
    message = ''

    if (.not. this%ready) then
      call fail(VAR_ERR_NOT_READY, 'variable table is not ready', status, message)
      return
    end if

    if (image%input_count() /= int(this%config%n_inputs) &
        .or. image%output_count() /= int(this%config%n_outputs) &
        .or. image%memory_count() /= int(this%config%n_memory_bits) &
        .or. image%local_count() /= int(this%config%n_local_bits)) then
      call fail(VAR_ERR_IMAGE, 'the process image and the variable table were ' &
        // 'not built with the same settings', status, message)
      return
    end if

    do i = 1, this%n_vars
      io_status = IO_OK
      io_status_2 = IO_OK
      select case (this%vars(i)%area)
      case (AREA_MEMORY)
        call image%set_memory_initial(this%vars(i)%channel, this%vars(i)%initial, io_status)
        call image%set_retain(this%vars(i)%channel, this%vars(i)%retain, io_status_2)
      case (VAR_AREA_LOCAL)
        call image%set_local_initial(this%vars(i)%channel, this%vars(i)%initial, io_status)
        call image%set_local_retain(this%vars(i)%channel, this%vars(i)%retain, io_status_2)
      end select
      if (io_status /= IO_OK .or. io_status_2 /= IO_OK) then
        call fail(VAR_ERR_IMAGE, '"' // trim(this%vars(i)%name) &
          // '": the process image refused this variable', status, message)
        return
      end if
    end do

    call image%reset_cold()
  end subroutine table_configure_image

  !> Lit la valeur d'une variable dans l'image. Rend faux si refusé.
  subroutine table_get(this, image, index, value, status)
    class(var_table_t), intent(in) :: this
    type(io_image_t), intent(in) :: image
    integer, intent(in) :: index
    logical, intent(out) :: value
    integer, intent(out) :: status
    integer :: io_status

    value = .false.
    if (.not. this%ready) then
      status = VAR_ERR_NOT_READY
      return
    end if
    if (.not. valid_index(this, index)) then
      status = VAR_ERR_INDEX
      return
    end if

    select case (this%vars(index)%area)
    case (AREA_INPUT)
      value = image%input(this%vars(index)%channel, io_status)
    case (AREA_OUTPUT)
      value = image%output(this%vars(index)%channel, io_status)
    case (AREA_MEMORY)
      value = image%memory_bit(this%vars(index)%channel, io_status)
    case default
      value = image%local_bit(this%vars(index)%channel, io_status)
    end select
    status = merge(VAR_OK, VAR_ERR_IMAGE, io_status == IO_OK)
  end subroutine table_get

  !> Écrit la valeur d'une variable dans l'image. Une entrée ne s'écrit pas.
  subroutine table_set(this, image, index, value, status)
    class(var_table_t), intent(in) :: this
    type(io_image_t), intent(inout) :: image
    integer, intent(in) :: index
    logical, intent(in) :: value
    integer, intent(out) :: status
    integer :: io_status

    if (.not. this%ready) then
      status = VAR_ERR_NOT_READY
      return
    end if
    if (.not. valid_index(this, index)) then
      status = VAR_ERR_INDEX
      return
    end if

    select case (this%vars(index)%area)
    case (AREA_INPUT)
      status = VAR_ERR_READ_ONLY
      return
    case (AREA_OUTPUT)
      call image%set_output(this%vars(index)%channel, value, io_status)
    case (AREA_MEMORY)
      call image%set_memory_bit(this%vars(index)%channel, value, io_status)
    case default
      call image%set_local_bit(this%vars(index)%channel, value, io_status)
    end select
    status = merge(VAR_OK, VAR_ERR_IMAGE, io_status == IO_OK)
  end subroutine table_set

  !> Dit si un numéro de variable existe dans la table.
  pure function valid_index(this, index) result(answer)
    class(var_table_t), intent(in) :: this
    integer, intent(in) :: index
    logical :: answer

    answer = this%ready .and. index >= 1 .and. index <= this%n_vars
  end function valid_index

  !> Double la place réservée aux variables.
  subroutine grow(this)
    class(var_table_t), intent(inout) :: this
    type(var_t), allocatable :: bigger(:)

    allocate(bigger(2 * size(this%vars)))
    bigger(1:this%n_vars) = this%vars(1:this%n_vars)
    call move_alloc(bigger, this%vars)
  end subroutine grow

  !> Contrôle l'écriture d'un nom : des lettres sans accent, des chiffres et
  !> des tirets bas, sans commencer par un chiffre.
  subroutine check_name(name, status, message)
    character(len=*), intent(in) :: name
    integer, intent(out) :: status
    character(len=*), intent(out) :: message
    integer :: i
    character(len=1) :: c

    status = VAR_OK
    message = ''

    if (len(name) == 0) then
      call fail(VAR_ERR_NAME_EMPTY, 'variable name is empty', status, message)
      return
    end if
    if (len(name) > VAR_NAME_MAX_LEN) then
      write(message, '(a,a,a,i0,a)') '"', name(1:20), &
        '...": a variable name must not exceed ', VAR_NAME_MAX_LEN, ' characters'
      status = VAR_ERR_NAME_TOO_LONG
      return
    end if

    c = name(1:1)
    if (c >= '0' .and. c <= '9') then
      call fail(VAR_ERR_NAME_SYNTAX, '"' // name &
        // '": a variable name must not start with a digit', status, message)
      return
    end if
    do i = 1, len(name)
      c = name(i:i)
      if (.not. ((c >= 'a' .and. c <= 'z') .or. (c >= 'A' .and. c <= 'Z') &
          .or. (c >= '0' .and. c <= '9') .or. c == '_')) then
        call fail(VAR_ERR_NAME_SYNTAX, '"' // name // '": a variable name may only ' &
          // 'contain letters without accent, digits and underscores', status, message)
        return
      end if
    end do
  end subroutine check_name

  !> Range un code d'erreur et son message.
  subroutine fail(code, text, status, message)
    integer, intent(in) :: code
    character(len=*), intent(in) :: text
    integer, intent(out) :: status
    character(len=*), intent(out) :: message

    status = code
    message = text
  end subroutine fail

  !> Rend un texte en minuscules.
  pure function to_lower(text) result(lower)
    character(len=*), intent(in) :: text
    character(len=len(text)) :: lower
    integer :: i

    lower = text
    do i = 1, len(text)
      if (text(i:i) >= 'A' .and. text(i:i) <= 'Z') then
        lower(i:i) = achar(iachar(text(i:i)) - iachar('A') + iachar('a'))
      end if
    end do
  end function to_lower

end module api314_variables
