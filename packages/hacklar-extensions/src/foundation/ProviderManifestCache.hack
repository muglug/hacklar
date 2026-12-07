namespace Hacklar;

use namespace HH\Lib\{C, OS, Regex, Str, Vec};
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Foundation\ProviderManifest;
use type Illuminate\Support\ServiceProvider;

newtype ProviderClassName as string = string;

final class ProviderManifestCache {
    const int VERSION = 1;
    const int MAX_BYTES = 1048576;

    public function __construct(private string $path) {
        invariant(
            $path !== '' &&
                !Str\contains($path, "\0") &&
                !Str\contains($path, '://'),
            'Provider manifest cache needs a local file path',
        );
    }

    public function load(
        vec<class<ServiceProvider>> $providers,
    ): ?ProviderManifest {
        \clearstatcache();
        if (!\is_file($this->path) || \is_link($this->path)) return null;

        try {
            $file = OS\open(
                $this->path,
                OS\O_RDONLY | OS\O_NOFOLLOW | OS\O_NONBLOCK,
            );
            try {
                $json = self::readLimited($file);
            } finally {
                OS\close($file);
            }
            if ($json is null) return null;
            $data = \json_decode($json, true, 16, \JSON_FB_HACK_ARRAYS);
            return self::decode($data, $providers);
        } catch (\Throwable $_failure) {
            // The cache is optional. Provider registration runs outside this fallback.
            return null;
        }
    }

    public function store(ProviderManifest $manifest): void {
        $deferred = dict[];
        foreach ($manifest['deferred'] as $name => $provider)
            $deferred[$name] = self::className($provider);
        $when = dict[];
        foreach ($manifest['when'] as list($provider, $events))
            $when[self::className($provider)] = $events;

        $json = \json_encode(shape(
            'version' => self::VERSION,
            'providers' => Vec\map(
                $manifest['providers'],
                $class ==> self::className($class),
            ),
            'eager' =>
                Vec\map($manifest['eager'], $class ==> self::className($class)),
            'deferred' => $deferred,
            'when' => $when,
        ));
        if (!($json is string) || Str\length($json) > self::MAX_BYTES) return;

        if (\is_dir($this->path)) return;
        try {
            list($file, $temp) =
                OS\mkstemp(\dirname($this->path).'/.providers-XXXXXX');
            try {
                try {
                    self::writeAll($file, $json);
                } finally {
                    OS\close($file);
                }
                invariant(
                    \rename($temp, $this->path),
                    'Cannot publish provider manifest',
                );
            } finally {
                if (\is_file($temp)) \unlink($temp);
            }
        } catch (\Throwable $_failure) {
            // A read-only or absent cache directory cannot prevent bootstrap.
        }
    }

    private static function readLimited(OS\FileDescriptor $file): ?string {
        $bytes = '';
        while (Str\length($bytes) <= self::MAX_BYTES) {
            $available = self::MAX_BYTES + 1 - Str\length($bytes);
            $chunk = OS\read($file, $available);
            if ($chunk === '') return $bytes;
            $bytes .= $chunk;
        }
        return null;
    }

    private static function writeAll(
        OS\FileDescriptor $file,
        string $bytes,
    ): void {
        $offset = 0;
        while ($offset < Str\length($bytes)) {
            $written = OS\write($file, Str\slice($bytes, $offset));
            invariant($written > 0, 'Incomplete provider manifest write');
            $offset += $written;
        }
    }

    private static function decode(
        mixed $data,
        vec<class<ServiceProvider>> $providers,
    ): ?ProviderManifest {
        if (
            !($data is dict<_, _>) ||
            ($data['version'] ?? null) !== self::VERSION ||
            ($data['providers'] ?? null) !==
                Vec\map($providers, $provider ==> self::className($provider))
        ) return null;

        $storedWhen = $data['when'] ?? null;
        $storedDeferred = $data['deferred'] ?? null;
        if (!($storedWhen is dict<_, _>) || !($storedDeferred is dict<_, _>))
            return null;

        $eager = vec[];
        $when = vec[];
        $deferredProviders = dict[];
        $seen = keyset[];
        $contract = self::className(DeferrableProvider::class);
        foreach ($providers as $provider) {
            $name = self::className($provider);
            if (C\contains($seen, $name)) continue;
            $seen[] = $name;

            if (!C\contains_key($storedWhen, $name)) {
                $eager[] = $provider;
                continue;
            }
            $eventNames = $storedWhen[$name];
            if (!\is_subclass_of($name, $contract) || !($eventNames is vec<_>))
                return null;
            $events = vec[];
            foreach ($eventNames as $eventName) {
                $event = self::resolveName($eventName);
                if ($event is null) return null;
                $events[] = $event;
            }
            $when[] = tuple($provider, $events);
            $deferredProviders[$name] = $provider;
        }
        if (
            C\count($storedWhen) !== C\count($deferredProviders) ||
            ($data['eager'] ?? null) !==
                Vec\map($eager, $provider ==> self::className($provider))
        ) return null;

        $deferred = dict[];
        foreach ($storedDeferred as $name => $providerName) {
            if (!($name is string) || !($providerName is string)) return null;
            $provider = $deferredProviders[$providerName] ?? null;
            $service = self::resolveName($name);
            if ($provider is null || $service is null) return null;
            $deferred[$service] = $provider;
        }
        return shape(
            'providers' => $providers,
            'eager' => $eager,
            'deferred' => $deferred,
            'when' => $when,
        );
    }

    public static function className(class<nonnull> $class): ProviderClassName {
        return (string)\HH\class_to_classname($class);
    }

    private static function resolveName(mixed $name): ?ProviderClassName {
        if (
            !($name is string) ||
            !Regex\matches(
                $name,
                re'/^[A-Za-z_][A-Za-z_0-9]*(?:\\\\[A-Za-z_][A-Za-z_0-9]*)*$/D',
            )
        ) return null;

        if (\class_exists($name) || \enum_exists($name))
            $declared = \get_declared_classes();
        else if (\interface_exists($name))
            $declared = \get_declared_interfaces();
        else return null;

        return
            $declared is vec<_> && C\contains($declared, $name) ? $name : null;
    }
}
