<?php
$path=parse_url($_SERVER['REQUEST_URI'],PHP_URL_PATH) ?: '/';
if (preg_match('#^/api/ai/suggest-priority/?$#',$path)) {
  require __DIR__.'/public/ai.php';
  return true;
}
if (preg_match('#^/api(?:/|$)#',$path)) {
  require __DIR__.'/public/index.php';
  return true;
}
$file=__DIR__.'/public'.rawurldecode($path);
if ($path!=='/' && is_file($file)) return false;
require __DIR__.'/public/index.php';
return true;
