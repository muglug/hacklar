namespace Illuminate\Image\Drivers;

use type HackCompat\Image\ImageDecoder;
use type HackCompat\Image\Gd\GdDecoder;
use type Illuminate\Image\ImageException;

// Laravel's Illuminate\Image\Drivers\GdDriver, over the gd extension.
final class GdDriver extends InterventionDriver {
    // Create the underlying image decoder.
    <<__Override>>
    protected function createManager(): ImageDecoder {
        return new GdDecoder();
    }

    // Ensure the gd extension is loaded.
    <<__Override>>
    public function ensureRequirementsAreMet(): void {
        if (!\extension_loaded('gd')) {
            throw new ImageException(
                'The GD extension is required to use this driver.',
            );
        }
    }
}
