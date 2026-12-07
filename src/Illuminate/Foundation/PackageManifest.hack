namespace Illuminate\Foundation;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Support\ServiceProvider;
use type Hacklar\PackageDefinition;

final class PackageManifest {
    public function __construct(
        private dict<string, PackageDefinition> $packages,
        private keyset<string> $dontDiscover = keyset[],
    ) {}

    public function providers(): vec<class<ServiceProvider>> {
        if (C\contains($this->dontDiscover, '*')) return vec[];
        $ignored = $this->dontDiscover;
        foreach ($this->packages as $package)
            foreach ($package['dont_discover'] ?? vec[] as $name)
                $ignored[] = $name;

        $providers = vec[];
        foreach ($this->packages as $name => $package) {
            if (!C\contains($ignored, $name))
                $providers =
                    Vec\concat($providers, $package['providers'] ?? vec[]);
        }
        return $providers;
    }
}
