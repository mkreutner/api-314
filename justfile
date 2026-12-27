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

# Objets du moteur, sans la réalisation de l'interface matériel
engine_objs := build_dir + "/hal.o " + build_dir + "/config.o " + build_dir + "/clock.o " + build_dir + "/io_image.o " + build_dir + "/engine.o"

# Objets de la réalisation vide et de ses fonctions de test
null_objs := build_dir + "/hal_null.o " + build_dir + "/hal_null_test.o"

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
    {{fc}} {{fflags}} -J {{build_dir}} -c src/engine/io_image.f90 -o {{build_dir}}/io_image.o
    {{fc}} {{fflags}} -J {{build_dir}} -c src/engine/engine.f90 -o {{build_dir}}/engine.o
    {{fc}} {{fflags}} -J {{build_dir}} -c src/main.f90 -o {{build_dir}}/main.o
    {{fc}} {{engine_objs}} {{build_dir}}/hal_{{hal}}.o {{build_dir}}/main.o -o {{build_dir}}/api314

# Lance l'automate
run: build
    ./{{build_dir}}/api314

# Compile et lance les tests. Ils utilisent toujours la réalisation vide.
test: build _test-support (_test "test_config") (_test "test_hal") (_test "test_clock") (_test "test_io_image") (_test "test_engine")

# Supprime les fichiers produits
clean:
    rm -rf {{build_dir}}

# Compile la réalisation vide et ses fonctions de test
_test-support:
    {{cc}} {{cflags}} -c src/hal/null/hal_null.c -o {{build_dir}}/hal_null.o
    {{fc}} {{fflags}} -J {{build_dir}} -c src/hal/null/hal_null_test.f90 -o {{build_dir}}/hal_null_test.o

# Compile et lance un test
_test name:
    {{fc}} {{fflags}} -J {{build_dir}} -c tests/{{name}}.f90 -o {{build_dir}}/{{name}}.o
    {{fc}} {{engine_objs}} {{null_objs}} {{build_dir}}/{{name}}.o -o {{build_dir}}/{{name}}
    ./{{build_dir}}/{{name}}
