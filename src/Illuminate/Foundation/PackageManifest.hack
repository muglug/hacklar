namespace Illuminate\Foundation;

use namespace HH\Lib\{C, Dict, Vec};
use type Illuminate\Support\ServiceProvider;
use type Hacklar\PackageDefinition;

/**
 * Laravel builds this from Composer's installed.json and caches it; here
 * packages are installed in code, so build(), write() and format() have
 * no counterpart and the manifest is computed on read.
 */
final class PackageManifest {
    public function __construct(
        private dict<string, PackageDefinition> $packages,
        private keyset<string> $dontDiscover = keyset[],
    ) {}

    public function providers(): vec<class<ServiceProvider>> {
        return Vec\flatten(Vec\map(
            $this->getManifest(),
            $package ==> $package['providers'] ?? vec[],
        ));
    }

    // The discoverable packages, by name: Laravel's public $manifest.
    public function manifest(): dict<string, PackageDefinition> {
        return $this->getManifest();
    }

    // The discoverable packages, by name.
    protected function getManifest(): dict<string, PackageDefinition> {
        $ignore = $this->packagesToIgnore();
        if (C\contains($ignore, '*')) return dict[];
        foreach ($this->packages as $package)
            foreach ($package['dont_discover'] ?? vec[] as $name)
                $ignore[] = $name;
        return Dict\filter_with_key(
            $this->packages,
            ($name, $_) ==> !C\contains($ignore, $name),
        );
    }

    // The application's own dont-discover list; '*' ignores every package.
    protected function packagesToIgnore(): keyset<string> {
        return $this->dontDiscover;
    }
}
