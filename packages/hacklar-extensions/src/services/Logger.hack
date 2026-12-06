namespace Hacklar;

use namespace HH\Lib\{C, Dict, Str};
enum LogLevel: string as string {
    DEBUG = 'debug';
    INFO = 'info';
    WARNING = 'warning';
    ERROR = 'error';
}

enum LogFormat: string {
    JSON = 'json';
    TEXT = 'text';
}

type LogChannel = shape(
    'level' => \Hacklar\LogLevel,
    'format' => \Hacklar\LogFormat,
    'write' => (function(string): void),
);
