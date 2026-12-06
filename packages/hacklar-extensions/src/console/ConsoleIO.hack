namespace Hacklar;

use namespace HH\Lib\{C, IO, OS, Str, Vec};
type ConsoleItem<T> = shape('value' => T, 'label' => string, ?'hint' => string);
