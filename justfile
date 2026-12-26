# Compilation et essais d'API-314

# Compilateur Fortran
fc := "gfortran"

# Options : norme Fortran 2018, tous les avertissements, traités comme des erreurs
fflags := "-std=f2018 -pedantic -Wall -Wextra -Werror -fimplicit-none -fcheck=all -g"

# Dossier des fichiers produits
build_dir := "build"

# Liste les commandes disponibles
default:
    @just --list

# Compile l'automate
build:
    mkdir -p {{build_dir}}
    {{fc}} {{fflags}} -J {{build_dir}} -c src/engine/config.f90 -o {{build_dir}}/config.o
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

# Supprime les fichiers produits
clean:
    rm -rf {{build_dir}}
