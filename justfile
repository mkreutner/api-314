# Compilation et essais d'API-314

# Compilateurs
fc := "gfortran"
cc := "gcc"

# Fortran : norme 2018, tous les avertissements, traités comme des erreurs
fflags := "-std=f2018 -pedantic -Wall -Wextra -Werror -fimplicit-none -fcheck=all -g"

# C : norme C11, tous les avertissements, traités comme des erreurs
cflags := "-std=c11 -pedantic -Wall -Wextra -Werror -g"

# Réalisation de l'interface matériel. Pour en changer : just hal=sim build
hal := "null"

# Dossier des fichiers produits
build_dir := "build"

# Liste les commandes disponibles
default:
    @just --list

# Compile l'automate
build:
    mkdir -p {{build_dir}}
    {{cc}} {{cflags}} -c src/hal/{{hal}}/hal_{{hal}}.c -o {{build_dir}}/hal_{{hal}}.o
    {{fc}} {{fflags}} -J {{build_dir}} -c src/hal/hal.f90 -o {{build_dir}}/hal.o
    {{fc}} {{fflags}} -J {{build_dir}} -c src/engine/config.f90 -o {{build_dir}}/config.o
    {{fc}} {{fflags}} -J {{build_dir}} -c src/engine/clock.f90 -o {{build_dir}}/clock.o
    {{fc}} {{fflags}} -J {{build_dir}} -c src/main.f90 -o {{build_dir}}/main.o
    {{fc}} {{build_dir}}/config.o {{build_dir}}/main.o -o {{build_dir}}/api314

# Lance l'automate
run: build
    ./{{build_dir}}/api314

# Compile et lance les tests
test: build
    {{fc}} {{fflags}} -J {{build_dir}} -c tests/test_config.f90 -o {{build_dir}}/test_config.o
    {{fc}} {{build_dir}}/config.o {{build_dir}}/test_config.o -o {{build_dir}}/test_config
    ./{{build_dir}}/test_config
    {{fc}} {{fflags}} -J {{build_dir}} -c tests/test_hal.f90 -o {{build_dir}}/test_hal.o
    {{fc}} {{build_dir}}/hal.o {{build_dir}}/hal_{{hal}}.o {{build_dir}}/test_hal.o -o {{build_dir}}/test_hal
    ./{{build_dir}}/test_hal
    {{fc}} {{fflags}} -J {{build_dir}} -c tests/test_clock.f90 -o {{build_dir}}/test_clock.o
    {{fc}} {{build_dir}}/clock.o {{build_dir}}/hal.o {{build_dir}}/hal_{{hal}}.o {{build_dir}}/test_clock.o -o {{build_dir}}/test_clock
    ./{{build_dir}}/test_clock

# Supprime les fichiers produits
clean:
    rm -rf {{build_dir}}
