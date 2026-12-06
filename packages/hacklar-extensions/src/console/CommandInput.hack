namespace Hacklar;

use namespace HH\Lib\{C, Str};
enum OptionType: string {
    FLAG = 'flag';
    VALUE = 'value';
}

final class CommandUsageError extends \InvalidArgumentException {}
