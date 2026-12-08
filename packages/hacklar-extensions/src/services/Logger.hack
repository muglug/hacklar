namespace Hacklar;

use namespace HH\Lib\{C, Dict, Str};

type LogChannel = shape(
    'level' => \Hacklar\LogLevel,
    'format' => \Hacklar\LogFormat,
    'write' => (function(string): void),
);
