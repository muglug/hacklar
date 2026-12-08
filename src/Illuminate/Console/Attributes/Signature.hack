namespace Illuminate\Console\Attributes;

// A command's signature, in Laravel's "name {argument} {--option}" form,
// and optionally its aliases. Read by Command::registerSignature().
final class Signature implements \HH\ClassAttribute {
    public function __construct(
        public string $signature,
        public ?vec<string> $aliases = null,
    )[] {}
}
