<?php

// mago patches (see mozsearch's tools/src/bin/php-indexer.rs's --patches) of
// libphutil's (arcanist's) utility functions, whose docblocks say they return
// `wild`, as generics: `id(new X())->...` chains (6,600 in Phabricator)
// resolve as `X`'s, `head()`/`last()`/`idx()` return their arrays' elements,
// and `newv()` its class's instance.

/**
 * @template T
 * @param T $x
 * @return T
 */
function id($x) {}

/**
 * @template T
 * @param array<array-key, T> $arr
 * @return T|false
 */
function head(array $arr) {}

/**
 * @template T
 * @param array<array-key, T> $arr
 * @return T|false
 */
function last(array $arr) {}

/**
 * @template T
 * @template D
 * @param array<array-key, T> $array
 * @param array-key $key
 * @param D $default
 * @return T|D
 */
function idx(array $array, $key, $default = null) {}

/**
 * @template T of object
 * @param class-string<T> $class_name
 * @return T
 */
function newv($class_name, array $argv) {}
