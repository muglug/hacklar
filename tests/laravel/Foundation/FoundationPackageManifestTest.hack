namespace Hacklar\Test\Laravel\Foundation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\PackageManifest;
use type Illuminate\Support\ServiceProvider;

/**
 * Port of laravel/framework tests/Foundation/FoundationPackageManifestTest.php.
 *
 * Laravel reads the fixture's vendor/composer/installed.json; Hack packages
 * are declared in code, so the fixture's five packages are the dict below
 * and the provider strings foo, bar and baz are provider classes. The
 * aliases assertion is left out: facade aliases are class_alias magic.
 */
final class FoundationPackageManifestTest extends TestCase {
    public function testAssetLoading(): void {
        $manifest = new PackageManifest(dict[
            'vendor_a/package_a' => shape(
                'providers' => vec[PackageManifestFoo::class],
                'dont_discover' => vec['vendor_a/package_d'],
            ),
            'vendor_a/package_b' => shape(
                'providers' =>
                    vec[PackageManifestBar::class, PackageManifestBaz::class],
                'dont_discover' => vec['vendor_a/package_e'],
            ),
            'vendor_a/package_c' => shape(),
            'vendor_a/package_d' => shape(
                'providers' => vec[PackageManifestBazinga::class],
            ),
            'vendor_a/package_e' => shape(
                'providers' => vec[PackageManifestPenny::class],
            ),
        ]);

        self::assertEquals(
            vec[
                PackageManifestFoo::class,
                PackageManifestBar::class,
                PackageManifestBaz::class,
            ],
            $manifest->providers(),
        );
    }
}

final class PackageManifestFoo extends ServiceProvider {}
final class PackageManifestBar extends ServiceProvider {}
final class PackageManifestBaz extends ServiceProvider {}
final class PackageManifestBazinga extends ServiceProvider {}
final class PackageManifestPenny extends ServiceProvider {}

<<__EntryPoint>>
async function laravel_foundation_package_manifest_test(): Awaitable<void> {
    await (new FoundationPackageManifestTest())->run();
}
