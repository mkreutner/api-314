!> Tests de la table des variables.
!> Le programme s'arrête avec un code d'erreur au premier test qui échoue.
program test_variables
  use, intrinsic :: iso_fortran_env, only: error_unit, output_unit, int64
  use, intrinsic :: iso_c_binding, only: c_int, c_bool
  use api314_config, only: config_t
  use api314_address, only: AREA_INPUT, AREA_OUTPUT, AREA_MEMORY
  use api314_io_image, only: io_image_t, IO_OK
  use api314_variables
  use api314_hal, only: hal_init, hal_shutdown, HAL_OK
  use api314_hal_null_test, only: hal_null_set_input, hal_null_get_output
  implicit none

  ! Automate d'essai : 8 entrées, 8 sorties, 16 bits de mémoire, 3 bits locaux
  type(config_t), parameter :: CONFIG = &
    config_t(scan_period_ms=10, n_inputs=8, n_outputs=8, n_memory_bits=16, n_local_bits=3)

  call test_not_ready()
  call test_add_with_address()
  call test_add_without_address()
  call test_names()
  call test_names_ignore_case()
  call test_duplicates()
  call test_bad_addresses()
  call test_initial_and_retain_rules()
  call test_local_area_full()
  call test_many_variables()
  call test_get_and_set()
  call test_configure_image()
  call test_configure_image_refused()
  call test_signature()

  write(output_unit, '(a)') 'test_variables : 14 tests réussis'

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

  !> Déclare une variable et rend le code de retour.
  !> Contrôle au passage qu'un message accompagne chaque erreur, et seulement
  !> les erreurs.
  function add(table, name, address, initial, retain) result(status)
    type(var_table_t), intent(inout) :: table
    character(len=*), intent(in) :: name
    character(len=*), intent(in), optional :: address
    logical, intent(in), optional :: initial
    logical, intent(in), optional :: retain
    integer :: status
    character(len=256) :: message

    call table%add(name, status, message, address, initial, retain)
    call check((status == VAR_OK) .eqv. (len_trim(message) == 0), &
      'un message accompagne chaque erreur, et seulement les erreurs : ' // name)
  end function add

  !> Prépare le matériel et une image aux tailles de CONFIG.
  subroutine setup_image(image)
    type(io_image_t), intent(inout) :: image
    integer :: status

    call check(hal_init(int(CONFIG%n_inputs, c_int), int(CONFIG%n_outputs, c_int)) &
      == HAL_OK, 'préparation : hal_init réussit')
    call image%init(int(CONFIG%n_inputs), int(CONFIG%n_outputs), &
      int(CONFIG%n_memory_bits), int(CONFIG%n_local_bits), status)
    call check(status == IO_OK, 'préparation : init de l''image réussit')
  end subroutine setup_image

  subroutine test_not_ready()
    type(var_table_t) :: table
    type(io_image_t) :: image
    integer :: status
    logical :: value
    character(len=256) :: message

    call table%add('a', status, message)
    call check(status == VAR_ERR_NOT_READY, 'avant init, déclarer est refusé')
    call check(table%count() == 0, 'avant init, la table est vide')
    call check(table%find('a') == 0, 'avant init, rien n''est trouvé')
    call table%get(image, 1, value, status)
    call check(status == VAR_ERR_NOT_READY, 'avant init, lire est refusé')
    call table%set(image, 1, .true., status)
    call check(status == VAR_ERR_NOT_READY, 'avant init, écrire est refusé')
    call table%configure_image(image, status, message)
    call check(status == VAR_ERR_NOT_READY, 'avant init, configurer l''image est refusé')
  end subroutine test_not_ready

  subroutine test_add_with_address()
    type(var_table_t) :: table
    integer :: i

    call table%init(CONFIG)
    call check(add(table, 'bp_acquittement', '%IX0.0') == VAR_OK, 'une entrée est déclarée')
    call check(add(table, 'feu1_rouge', '%QX0.3') == VAR_OK, 'une sortie est déclarée')
    call check(add(table, 'defaut', '%MX1.2', initial=.true., retain=.true.) == VAR_OK, &
      'un bit de mémoire est déclaré, avec valeur initiale et rémanence')
    call check(table%count() == 3, 'la table contient trois variables')

    i = table%find('feu1_rouge')
    call check(i == 2, 'la sortie est la deuxième variable')
    call check(table%name_of(i) == 'feu1_rouge', 'son nom est rendu')
    call check(table%area_of(i) == AREA_OUTPUT .and. table%channel_of(i) == 4, &
      '%QX0.3 est la sortie n° 4')
    call check(table%address_of(i) == '%QX0.3', 'son adresse est rendue en texte')
    call check(.not. table%initial_of(i) .and. .not. table%is_retain(i), &
      'sans précision : valeur initiale fausse, non rémanente')

    i = table%find('defaut')
    call check(table%area_of(i) == AREA_MEMORY .and. table%channel_of(i) == 11, &
      '%MX1.2 est le bit de mémoire n° 11')
    call check(table%initial_of(i) .and. table%is_retain(i), &
      'valeur initiale et rémanence sont retenues')
    call check(table%area_of(table%find('bp_acquittement')) == AREA_INPUT, &
      '%IX0.0 est une entrée')

    call check(table%find('inconnue') == 0, 'une variable inconnue n''est pas trouvée')
    call check(table%name_of(0) == '' .and. table%name_of(4) == '', &
      'un numéro hors de la table rend un nom vide')
    call check(table%area_of(4) == 0 .and. table%channel_of(4) == 0, &
      'un numéro hors de la table rend la zone 0 et la voie 0')
  end subroutine test_add_with_address

  subroutine test_add_without_address()
    type(var_table_t) :: table
    integer :: i

    call table%init(CONFIG)
    call check(add(table, 'etape_1') == VAR_OK, 'une variable sans adresse est déclarée')
    call check(add(table, 'etape_2', initial=.true.) == VAR_OK, &
      'une variable sans adresse peut avoir une valeur initiale')
    call check(add(table, 'memo', retain=.true.) == VAR_OK, &
      'une variable sans adresse peut être rémanente')

    i = table%find('etape_2')
    call check(table%area_of(i) == VAR_AREA_LOCAL, 'elle est rangée dans la zone locale')
    call check(table%channel_of(i) == 2, 'elle reçoit le deuxième bit local')
    call check(table%address_of(i) == '', 'elle n''a pas d''adresse')
    call check(table%channel_of(table%find('memo')) == 3, 'la suivante reçoit le troisième')
  end subroutine test_add_without_address

  subroutine test_names()
    type(var_table_t) :: table

    call table%init(CONFIG)
    call check(add(table, '') == VAR_ERR_NAME_EMPTY, 'un nom vide est refusé')
    call check(add(table, '   ') == VAR_ERR_NAME_EMPTY, 'un nom fait d''espaces est refusé')
    call check(add(table, '2feux') == VAR_ERR_NAME_SYNTAX, &
      'un nom qui commence par un chiffre est refusé')
    call check(add(table, 'feu-rouge') == VAR_ERR_NAME_SYNTAX, 'un tiret est refusé')
    call check(add(table, 'feu rouge') == VAR_ERR_NAME_SYNTAX, &
      'un espace au milieu est refusé')
    call check(add(table, 'défaut') == VAR_ERR_NAME_SYNTAX, 'une lettre accentuée est refusée')
    call check(add(table, '%IX0.0') == VAR_ERR_NAME_SYNTAX, 'une adresse n''est pas un nom')
    call check(add(table, repeat('a', VAR_NAME_MAX_LEN + 1)) == VAR_ERR_NAME_TOO_LONG, &
      'un nom trop long est refusé')
    call check(table%count() == 0, 'aucun nom refusé n''est entré dans la table')

    call check(add(table, repeat('a', VAR_NAME_MAX_LEN)) == VAR_OK, &
      'un nom de la longueur maximale est accepté')
    call check(add(table, '_interne') == VAR_OK, 'un nom qui commence par un tiret bas est accepté')
    call check(add(table, '  Feu_1  ') == VAR_OK, 'les espaces autour du nom sont ignorés')
    call check(table%name_of(3) == 'Feu_1', 'le nom est rangé sans ses espaces')
  end subroutine test_names

  subroutine test_names_ignore_case()
    type(var_table_t) :: table

    call table%init(CONFIG)
    call check(add(table, 'Feu1_Rouge', '%QX0.0') == VAR_OK, 'préparation : déclarer réussit')
    call check(table%find('feu1_rouge') == 1, 'la variable est trouvée en minuscules')
    call check(table%find('FEU1_ROUGE') == 1, 'la variable est trouvée en majuscules')
    call check(table%find(' Feu1_Rouge ') == 1, 'la recherche ignore les espaces autour')
    call check(table%name_of(1) == 'Feu1_Rouge', 'le nom garde la casse de sa déclaration')
    call check(add(table, 'FEU1_rouge') == VAR_ERR_DUPLICATE, &
      'le même nom dans une autre casse est refusé')
  end subroutine test_names_ignore_case

  subroutine test_duplicates()
    type(var_table_t) :: table
    integer :: status
    character(len=256) :: message

    call table%init(CONFIG)
    call check(add(table, 'a', '%IX0.0') == VAR_OK, 'préparation : déclarer réussit')
    call check(add(table, 'a', '%IX0.1') == VAR_ERR_DUPLICATE, 'un nom déjà pris est refusé')
    call check(add(table, 'a') == VAR_ERR_DUPLICATE, 'un nom déjà pris est refusé sans adresse')
    call check(add(table, 'b', '%IX0.0') == VAR_ERR_ADDRESS_USED, &
      'une adresse déjà prise est refusée')
    call check(add(table, 'b', '%ix0.0') == VAR_ERR_ADDRESS_USED, &
      'une adresse déjà prise est refusée, même écrite en minuscules')
    call table%add('b', status, message, '%IX0.0')
    call check(index(message, '%IX0.0') > 0 .and. index(message, '"a"') > 0, &
      'le message nomme l''adresse et la variable qui l''occupe')
    call check(add(table, 'b', '%QX0.0') == VAR_OK, &
      'la même position dans une autre zone est acceptée')
    call check(table%count() == 2, 'les déclarations refusées n''ont pas changé la table')
  end subroutine test_duplicates

  subroutine test_bad_addresses()
    type(var_table_t) :: table
    integer :: status
    character(len=256) :: message

    call table%init(CONFIG)
    call check(add(table, 'a', '%I0.7') == VAR_ERR_ADDRESS, 'une adresse sans X est refusée')
    call check(add(table, 'a', '%IX0.8') == VAR_ERR_ADDRESS, 'un bit 8 est refusé')
    call check(add(table, 'a', '%IX1.0') == VAR_ERR_ADDRESS, &
      'une entrée hors de l''automate est refusée')
    call check(add(table, 'a', '%MX2.0') == VAR_ERR_ADDRESS, &
      'un bit de mémoire hors de l''automate est refusé')
    call check(add(table, 'a', '') == VAR_ERR_ADDRESS, 'une adresse vide est refusée')
    call table%add('capteur', status, message, '%IX0.8')
    call check(index(message, '"capteur"') == 1 .and. index(message, 'between 0 and 7') > 0, &
      'le message nomme la variable et reprend celui de l''adresse')
    call check(table%count() == 0, 'aucune déclaration refusée n''est entrée dans la table')
  end subroutine test_bad_addresses

  subroutine test_initial_and_retain_rules()
    type(var_table_t) :: table

    call table%init(CONFIG)
    call check(add(table, 'a', '%IX0.0', initial=.true.) == VAR_ERR_INITIAL, &
      'une valeur initiale sur une entrée est refusée')
    call check(add(table, 'a', '%QX0.0', initial=.true.) == VAR_ERR_INITIAL, &
      'une valeur initiale sur une sortie est refusée')
    call check(add(table, 'a', '%IX0.0', retain=.true.) == VAR_ERR_RETAIN, &
      'une entrée rémanente est refusée')
    call check(add(table, 'a', '%QX0.0', retain=.true.) == VAR_ERR_RETAIN, &
      'une sortie rémanente est refusée')
    call check(add(table, 'a', '%IX0.0', initial=.false., retain=.false.) == VAR_OK, &
      'une entrée sans valeur initiale ni rémanence est acceptée')
    call check(add(table, 'b', '%MX0.0', initial=.true., retain=.true.) == VAR_OK, &
      'un bit de mémoire accepte les deux')
  end subroutine test_initial_and_retain_rules

  subroutine test_local_area_full()
    type(var_table_t) :: table
    integer :: status
    character(len=256) :: message

    call table%init(CONFIG)
    call check(add(table, 'a') == VAR_OK .and. add(table, 'b') == VAR_OK &
      .and. add(table, 'c') == VAR_OK, 'les trois bits locaux sont attribués')
    call check(add(table, 'd') == VAR_ERR_FULL, 'une quatrième variable sans adresse est refusée')
    call table%add('d', status, message)
    call check(index(message, 'n_local_bits') > 0, 'le message nomme le réglage à augmenter')
    call check(add(table, 'd', '%MX0.0') == VAR_OK, &
      'zone locale pleine, une variable avec adresse est encore acceptée')

    ! Une déclaration refusée ne consomme aucun bit local
    call table%init(CONFIG)
    call check(add(table, '2a') /= VAR_OK .and. add(table, '2b') /= VAR_OK, &
      'préparation : deux déclarations refusées')
    call check(add(table, 'a') == VAR_OK .and. add(table, 'b') == VAR_OK &
      .and. add(table, 'c') == VAR_OK, 'les trois bits locaux sont encore libres')
  end subroutine test_local_area_full

  subroutine test_many_variables()
    type(var_table_t) :: table
    type(config_t) :: big
    character(len=16) :: name
    integer :: i

    ! Plus de variables que la place réservée à la création de la table
    big = CONFIG
    big%n_local_bits = 200
    call table%init(big)
    do i = 1, 200
      write(name, '(a,i0)') 'v_', i
      call check(add(table, trim(name)) == VAR_OK, 'une variable de plus est acceptée')
    end do
    call check(table%count() == 200, 'la table contient 200 variables')
    call check(table%find('v_1') == 1 .and. table%find('v_137') == 137 &
      .and. table%find('v_200') == 200, 'chaque variable est retrouvée')
    call check(table%channel_of(137) == 137, 'chaque variable a gardé son bit')

    call table%init(CONFIG)
    call check(table%count() == 0, 'un second init vide la table')
  end subroutine test_many_variables

  subroutine test_get_and_set()
    type(var_table_t) :: table
    type(io_image_t) :: image
    integer :: i_in, i_out, i_mem, i_loc, status
    logical :: value

    call table%init(CONFIG)
    call check(add(table, 'entree', '%IX0.2') == VAR_OK .and. add(table, 'sortie', '%QX0.5') &
      == VAR_OK .and. add(table, 'memoire', '%MX1.7') == VAR_OK &
      .and. add(table, 'locale') == VAR_OK, 'préparation : quatre variables')
    i_in = table%find('entree')
    i_out = table%find('sortie')
    i_mem = table%find('memoire')
    i_loc = table%find('locale')
    call setup_image(image)

    ! L'entrée : lue depuis le matériel, jamais écrite
    call check(hal_null_set_input(2_c_int, .true._c_bool) == HAL_OK, 'le test met l''entrée 3 à 1')
    call image%read_inputs(status)
    call table%get(image, i_in, value, status)
    call check(status == VAR_OK .and. value, 'la variable d''entrée vaut vrai')
    call table%set(image, i_in, .false., status)
    call check(status == VAR_ERR_READ_ONLY, 'écrire une variable d''entrée est refusé')
    call table%get(image, i_in, value, status)
    call check(value, 'l''entrée n''a pas changé')

    ! La sortie : écrite dans l'image, puis sur le matériel
    call table%set(image, i_out, .true., status)
    call check(status == VAR_OK, 'écrire une variable de sortie réussit')
    call table%get(image, i_out, value, status)
    call check(status == VAR_OK .and. value, 'la variable de sortie est relue à vrai')
    call image%write_outputs(status)
    call check(hal_null_get_output(5_c_int) == 1_c_int, 'la sortie 6 du matériel est à 1')

    ! La mémoire et la zone locale
    call table%set(image, i_mem, .true., status)
    call check(status == VAR_OK .and. image%memory_bit(16), &
      'écrire la variable de mémoire écrit le bit %MX1.7')
    call table%set(image, i_loc, .true., status)
    call check(status == VAR_OK .and. image%local_bit(1), &
      'écrire la variable locale écrit le premier bit local')
    call table%get(image, i_loc, value, status)
    call check(status == VAR_OK .and. value, 'la variable locale est relue à vrai')
    call table%set(image, i_loc, .false., status)
    call table%get(image, i_loc, value, status)
    call check(.not. value, 'la variable locale remise à faux est relue à faux')

    call table%get(image, 0, value, status)
    call check(status == VAR_ERR_INDEX .and. .not. value, 'lire la variable 0 est refusé')
    call table%set(image, 5, .true., status)
    call check(status == VAR_ERR_INDEX, 'écrire une variable hors de la table est refusé')
    call hal_shutdown()
  end subroutine test_get_and_set

  subroutine test_configure_image()
    type(var_table_t) :: table
    type(io_image_t) :: image
    integer :: status
    logical :: value
    character(len=256) :: message

    call table%init(CONFIG)
    call check(add(table, 'pret', '%MX0.1', initial=.true.) == VAR_OK &
      .and. add(table, 'defaut', '%MX0.2', retain=.true.) == VAR_OK &
      .and. add(table, 'etape_0', initial=.true.) == VAR_OK &
      .and. add(table, 'compteur_plein', retain=.true.) == VAR_OK &
      .and. add(table, 'bouton', '%IX0.0') == VAR_OK, 'préparation : cinq variables')
    call setup_image(image)

    call table%configure_image(image, status, message)
    call check(status == VAR_OK .and. len_trim(message) == 0, 'configurer l''image réussit')
    call check(image%memory_bit(2), 'la valeur initiale vraie est appliquée en mémoire')
    call check(image%local_bit(1), 'la valeur initiale vraie est appliquée en zone locale')
    call check(.not. image%memory_bit(3) .and. .not. image%local_bit(2), &
      'les autres variables valent faux')
    call check(image%is_retain(3) .and. .not. image%is_retain(2), &
      'seul le bit de mémoire déclaré rémanent l''est')
    call check(image%is_local_retain(2) .and. .not. image%is_local_retain(1), &
      'seul le bit local déclaré rémanent l''est')
    call check(image%retain_count() == 2, 'deux bits sont rémanents en tout')

    ! Réinitialisation à chaud : l'ordinaire reprend sa valeur initiale,
    ! le rémanent garde la sienne
    call table%set(image, table%find('pret'), .false., status)
    call table%set(image, table%find('defaut'), .true., status)
    call table%set(image, table%find('compteur_plein'), .true., status)
    call image%reset_warm()
    call table%get(image, table%find('pret'), value, status)
    call check(value, 'à chaud, la variable ordinaire reprend sa valeur initiale')
    call table%get(image, table%find('defaut'), value, status)
    call check(value, 'à chaud, la variable rémanente garde sa valeur')
    call table%get(image, table%find('compteur_plein'), value, status)
    call check(value, 'à chaud, la variable locale rémanente garde sa valeur')

    call image%reset_cold()
    call table%get(image, table%find('defaut'), value, status)
    call check(.not. value, 'à froid, la variable rémanente reprend sa valeur initiale')
    call table%get(image, table%find('etape_0'), value, status)
    call check(value, 'à froid, la variable locale reprend sa valeur initiale')
    call hal_shutdown()
  end subroutine test_configure_image

  subroutine test_configure_image_refused()
    type(var_table_t) :: table
    type(io_image_t) :: image
    integer :: status
    character(len=256) :: message

    call table%init(CONFIG)
    call check(add(table, 'a') == VAR_OK, 'préparation : une variable')

    call table%configure_image(image, status, message)
    call check(status == VAR_ERR_IMAGE .and. len_trim(message) > 0, &
      'une image qui n''est pas prête est refusée avec un message')

    ! Une image d'une autre taille que celle de la table
    call image%init(int(CONFIG%n_inputs), int(CONFIG%n_outputs), &
      int(CONFIG%n_memory_bits), int(CONFIG%n_local_bits) + 1, status)
    call table%configure_image(image, status, message)
    call check(status == VAR_ERR_IMAGE, 'une image d''une autre taille est refusée')
    call check(index(message, 'same settings') > 0, 'le message dit pourquoi')
  end subroutine test_configure_image_refused

  !> Rend la signature d'une table de deux variables.
  function signature_of(name_1, address_1, initial_2, retain_2, config) result(signature)
    character(len=*), intent(in) :: name_1
    character(len=*), intent(in) :: address_1
    logical, intent(in) :: initial_2
    logical, intent(in) :: retain_2
    type(config_t), intent(in) :: config
    integer(int64) :: signature
    type(var_table_t) :: table

    call table%init(config)
    call check(add(table, name_1, address_1) == VAR_OK, 'préparation : première variable')
    call check(add(table, 'memo', initial=initial_2, retain=retain_2) == VAR_OK, &
      'préparation : seconde variable')
    signature = table%signature()
  end function signature_of

  subroutine test_signature()
    type(var_table_t) :: table
    type(config_t) :: bigger
    integer(int64) :: reference

    call check(table%signature() == 0_int64, 'avant init, la signature vaut zéro')
    call table%init(CONFIG)
    call check(table%signature() /= 0_int64, 'une table vide a une signature')

    reference = signature_of('bouton', '%IX0.0', .false., .true., CONFIG)
    call check(reference > 0_int64 .and. reference < 4294967296_int64, &
      'la signature tient sur 32 bits')
    call check(signature_of('bouton', '%IX0.0', .false., .true., CONFIG) == reference, &
      'deux tables identiques ont la même signature')
    call check(signature_of('BOUTON', '%ix0.0', .false., .true., CONFIG) == reference, &
      'la casse ne change pas la signature')

    call check(signature_of('bouton2', '%IX0.0', .false., .true., CONFIG) /= reference, &
      'un nom changé change la signature')
    call check(signature_of('bouton', '%IX0.1', .false., .true., CONFIG) /= reference, &
      'une adresse changée change la signature')
    call check(signature_of('bouton', '%QX0.0', .false., .true., CONFIG) /= reference, &
      'une zone changée change la signature')
    call check(signature_of('bouton', '%IX0.0', .true., .true., CONFIG) /= reference, &
      'une valeur initiale changée change la signature')
    call check(signature_of('bouton', '%IX0.0', .false., .false., CONFIG) /= reference, &
      'une rémanence changée change la signature')
    bigger = CONFIG
    bigger%n_memory_bits = CONFIG%n_memory_bits + 8
    call check(signature_of('bouton', '%IX0.0', .false., .true., bigger) /= reference, &
      'une taille de zone changée change la signature')

    call table%init(CONFIG)
    call check(add(table, 'bouton', '%IX0.0') == VAR_OK, 'préparation : une seule variable')
    call check(table%signature() /= reference, 'une variable en moins change la signature')
  end subroutine test_signature

end program test_variables
