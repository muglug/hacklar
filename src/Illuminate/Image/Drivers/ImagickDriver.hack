namespace Illuminate\Image\Drivers;

use type HackCompat\Image\ImageDecoder;
use type HackCompat\Image\Imagick\ImagickDecoder;
use type Illuminate\Image\ImageException;

// Laravel's Illuminate\Image\Drivers\ImagickDriver, over the imagick extension.
final class ImagickDriver extends InterventionDriver {
    // Create the underlying image decoder.
    <<__Override>>
    protected function createManager(): ImageDecoder {
        return new ImagickDecoder();
    }

    // Ensure the imagick extension is loaded.
    <<__Override>>
    public function ensureRequirementsAreMet(): void {
        if (!\extension_loaded('imagick')) {
            throw new ImageException(
                'The Imagick extension is required to use this driver.',
            );
        }
    }
}
