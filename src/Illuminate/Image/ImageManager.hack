namespace Illuminate\Image;

use namespace HH\Lib\C;
use type Illuminate\Config\Repository;
use type Illuminate\Contracts\Container\Container;
use type Illuminate\Contracts\Image\{
    Driver,
    Transformation,
    TransformationHandler,
};
use type Illuminate\Filesystem\{Filesystem, FilesystemManager};
use type Illuminate\Http\Client\Factory as HttpFactory;
use type Illuminate\Http\UploadedFile;
use type Illuminate\Image\Drivers\{GdDriver, ImagickDriver, InterventionDriver};

// A custom driver creator, given the container.
type ImageDriverCreator = (function(Container): Driver);

// Laravel's Illuminate\Image\ImageManager. There is no Support\Manager
// here, so the manager keeps its own driver cache and custom creators
// (driver, extend, getDrivers, forgetDrivers, getContainer, setContainer).
// Services resolve from the container by class: the config Repository
// (for images.default, when bound), Filesystem, FilesystemManager and the
// HTTP client Factory. Storage disks and the HTTP client are async; the
// lazy loaders of fromStorage and fromUrl join them, so images stay
// synchronous like Laravel's. Laravel's create{Name}Driver lookup by
// method name is an explicit switch.
final class ImageManager {
    // The registered transformation handlers.
    protected dict<
        string,
        dict<classname<Transformation>, TransformationHandler>,
    > $transformationHandlers = dict[];

    // The registered custom driver creators.
    protected dict<string, ImageDriverCreator> $customCreators = dict[];

    // The created drivers.
    protected dict<string, Driver> $drivers = dict[];

    // Create a new manager instance.
    public function __construct(protected Container $container) {}

    // Create an image instance from raw bytes.
    public function fromBytes(string $contents): Image {
        return new Image($contents);
    }

    // Create an image instance from a stream.
    public function fromStream(resource $stream): Image {
        return new Image(() ==> {
            $contents = \stream_get_contents($stream);

            if (!($contents is string) || $contents === '') {
                throw new ImageException('Invalid stream image data.');
            }

            return $contents;
        });
    }

    // Create an image instance from a base64 encoded string.
    public function fromBase64(string $base64): Image {
        return new Image(() ==> {
            $contents = \base64_decode($base64, true);

            if (!($contents is string) || $contents === '') {
                throw new ImageException('Invalid base64 image data.');
            }

            return $contents;
        });
    }

    // Create an image instance from a file path.
    public function fromPath(string $path): Image {
        return
            new Image(() ==> $this->container->get<Filesystem>()->get($path));
    }

    // Create an image instance from a storage disk path. Hack enum values
    // are their backing values, so a string-backed disk enum passes as is.
    public function fromStorage(string $path, ?string $disk = null): Image {
        return new Image(() ==> {
            $contents = \HH\Asio\join(
                $this->container
                    ->get<FilesystemManager>()
                    ->disk($disk)
                    ->read($path),
            );

            if ($contents is null) {
                throw new ImageException(
                    'The image ['.$path.'] does not exist on the disk.',
                );
            }

            return $contents;
        });
    }

    // Create an image instance from an uploaded file.
    public function fromUpload(UploadedFile $file): Image {
        return new Image(() ==> $file->get(), $file);
    }

    // Create an image instance from a URL.
    public function fromUrl(string $url): Image {
        return new Image(
            () ==>
                \HH\Asio\join($this->container->get<HttpFactory>()->get($url))
                    ->throw()
                    ->body(),
        );
    }

    // Get a driver instance.
    public function driver(?string $driver = null): Driver {
        $driver ??= $this->getDefaultDriver();

        $instance = $this->drivers[$driver] ?? null;
        if ($instance is null) {
            $instance = $this->createDriver($driver);
            $this->drivers[$driver] = $instance;
        }

        return $instance;
    }

    // Create a new driver instance.
    protected function createDriver(string $driver): Driver {
        if (C\contains_key($this->customCreators, $driver)) {
            $instance = $this->callCustomCreator($driver);
        } else {
            switch ($driver) {
                case 'gd':
                    $instance = $this->createGdDriver();
                    break;
                case 'imagick':
                    $instance = $this->createImagickDriver();
                    break;
                default:
                    throw new \InvalidArgumentException(
                        'Image driver ['.$driver.'] is not supported.',
                        0,
                        new \InvalidArgumentException(
                            'Driver ['.$driver.'] not supported.',
                        ),
                    );
            }
        }

        if ($instance is InterventionDriver) {
            $instance->ensureRequirementsAreMet();
        }

        $this->applyTransformationHandlers($driver, $instance);

        return $instance;
    }

    // Call a custom driver creator.
    protected function callCustomCreator(string $driver): Driver {
        return $this->customCreators[$driver]($this->container);
    }

    // Create the GD image driver.
    protected function createGdDriver(): GdDriver {
        return new GdDriver();
    }

    // Create the Imagick image driver.
    protected function createImagickDriver(): ImagickDriver {
        return new ImagickDriver();
    }

    // Register a custom driver creator.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function extend(string $driver, ImageDriverCreator $callback): this {
        $this->customCreators[$driver] = $callback;

        return $this;
    }

    // Register a transformation handler for the given driver.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function transformUsing(
        string $driver,
        classname<Transformation> $transformation,
        TransformationHandler $callback,
    ): this {
        $handlers = $this->transformationHandlers[$driver] ?? dict[];
        $handlers[$transformation] = $callback;
        $this->transformationHandlers[$driver] = $handlers;

        $instance = $this->drivers[$driver] ?? null;
        if ($instance is nonnull) {
            $this->applyTransformationHandlers($driver, $instance);
        }

        return $this;
    }

    // Apply registered transformation handlers to the given driver
    // instance.
    protected function applyTransformationHandlers(
        string $driver,
        Driver $instance,
    ): void {
        foreach (
            $this->transformationHandlers[$driver] ?? dict[] as
                $transformation => $callback
        ) {
            $instance->transformUsing($transformation, $callback);
        }
    }

    // Get the default image driver name.
    public function getDefaultDriver(): string {
        if (!$this->container->bound<Repository>()) {
            return 'gd';
        }

        $default =
            $this->container->get<Repository>()->get('images.default', 'gd');

        return $default is string ? $default : 'gd';
    }

    // Get all of the created drivers.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getDrivers(): dict<string, Driver> {
        return $this->drivers;
    }

    // Get the container instance used by the manager.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getContainer(): Container {
        return $this->container;
    }

    // Set the container instance used by the manager.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setContainer(Container $container): this {
        $this->container = $container;

        return $this;
    }

    // Forget all of the resolved driver instances.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function forgetDrivers(): this {
        $this->drivers = dict[];

        return $this;
    }
}
