namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\UploadedFile;
use type Illuminate\Http\Testing\FileFactory;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, RuleSet, Validator};
use type Illuminate\Validation\Rules\{File, ImageFile};

/**
 * Port of laravel/framework tests/Validation/ValidationImageFileRuleTest.php.
 *
 * UploadedFile::fake() is a FileFactory here, and the SVG fixture is
 * copied to Fixtures/. Nothing is left out.
 */
final class ValidationImageFileRuleTest extends TestCase {
    public function testDimensions(): void {
        $this->fails(
            File::image()->dimensions(
                Rule::dimensions()->width(100)->height(100),
            ),
            self::fake()->image('foo.png', 101, 101),
            vec['validation.dimensions'],
        );

        $this->passes(
            File::image()->dimensions(
                Rule::dimensions()->width(100)->height(100),
            ),
            self::fake()->image('foo.png', 100, 100),
        );
    }

    public function testDimensionsWithCustomImageSizeMethod(): void {
        // HHVM frees a tmpfile() handle after its last use, which removes
        // the file, so the empty file is made with tempnam() and removed at
        // the end.
        $path = \tempnam(\sys_get_temp_dir() as string, 'laravel-image')
            as string;

        $this->fails(
            File::image()->dimensions(
                Rule::dimensions()->width(100)->height(100),
            ),
            new ValidationImageFileRuleTestUploadedFileWithCustomImageSizeMethod(
                $path,
                'foo.png',
            ),
            vec['validation.dimensions'],
        );

        $this->passes(
            File::image()->dimensions(
                Rule::dimensions()->width(200)->height(200),
            ),
            new ValidationImageFileRuleTestUploadedFileWithCustomImageSizeMethod(
                $path,
                'foo.png',
            ),
        );

        \unlink($path);
    }

    public function testDimensionWithTheRatioMethod(): void {
        $this->fails(
            File::image()->dimensions(Rule::dimensions()->ratio(1)),
            self::fake()->image('foo.png', 105, 100),
            vec['validation.dimensions'],
        );

        $this->passes(
            File::image()->dimensions(Rule::dimensions()->ratio(1)),
            self::fake()->image('foo.png', 100, 100),
        );
    }

    public function testDimensionWithTheMinRatioMethod(): void {
        $this->passes(
            File::image()->dimensions(Rule::dimensions()->minRatio(1 / 2)),
            self::fake()->image('foo.png', 100, 100),
        );

        $this->passes(
            File::image()->dimensions(Rule::dimensions()->minRatio(2 / 3)),
            self::fake()->image('foo.png', 200, 300),
        );

        $this->fails(
            File::image()->dimensions(Rule::dimensions()->minRatio(1 / 2)),
            self::fake()->image('foo.png', 100, 300),
            vec['validation.dimensions'],
        );
    }

    public function testDimensionWithTheMaxRatioMethod(): void {
        $this->passes(
            File::image()->dimensions(Rule::dimensions()->maxRatio(1 / 2)),
            self::fake()->image('foo.png', 100, 300),
        );

        $this->passes(
            File::image()->dimensions(Rule::dimensions()->maxRatio(1 / 3)),
            self::fake()->image('foo.png', 100, 300),
        );

        $this->fails(
            File::image()->dimensions(Rule::dimensions()->maxRatio(1 / 2)),
            self::fake()->image('foo.png', 100, 100),
            vec['validation.dimensions'],
        );
    }

    public function testDimensionWithTheRatioBetweenMethod(): void {
        $this->fails(
            File::image()->dimensions(
                Rule::dimensions()->ratioBetween(1 / 3, 1 / 2),
            ),
            self::fake()->image('foo.png', 100, 100),
            vec['validation.dimensions'],
        );

        $this->passes(
            File::image()->dimensions(
                Rule::dimensions()->ratioBetween(1 / 3, 1 / 2),
            ),
            self::fake()->image('foo.png', 100, 200),
        );
    }

    public function testDefaultReturnsImageFileInstance(): void {
        self::assertInstanceOf(ImageFile::class, ImageFile::default());

        $this->fails(
            ImageFile::default(),
            self::fake()->createWithContent('foo.txt', 'Hello World!'),
            vec['validation.image'],
        );

        $this->passes(ImageFile::default(), self::fake()->image('foo.png'));
    }

    public function testDimensionsWithSvg(): void {
        $svg = new UploadedFile(
            __DIR__.'/Fixtures/image.svg',
            'image.svg',
            'image/svg+xml',
            null,
            true,
        );

        $this->fails(
            File::image()->dimensions(
                Rule::dimensions()->maxWidth(1)->maxHeight(1),
            ),
            $svg,
            vec['validation.image', 'validation.dimensions'],
        );

        $this->passes(
            File::image(true)->dimensions(
                Rule::dimensions()->maxWidth(1)->maxHeight(1),
            ),
            $svg,
        );

        $this->passes(
            File::types(vec['svg'])->rules(
                Rule::dimensions()->maxWidth(1)->maxHeight(1),
            ),
            $svg,
        );

        $this->fails(
            File::types(vec['png'])->rules(
                Rule::dimensions()->maxWidth(1)->maxHeight(1),
            ),
            $svg,
            vec['validation.mimes', 'validation.dimensions'],
        );
    }

    private function fails(
        RuleSet $rule,
        mixed $values,
        vec<string> $messages,
    ): void {
        $this->assertValidationRules($rule, $values, false, $messages);
    }

    private function passes(RuleSet $rule, mixed $values): void {
        $this->assertValidationRules($rule, $values, true, vec[]);
    }

    private function assertValidationRules(
        RuleSet $rule,
        mixed $values,
        bool $result,
        vec<string> $messages,
    ): void {
        // Arr::wrap: null is no values.
        $values = $values is vec<_>
            ? $values
            : ($values is null ? vec[] : vec[$values]);

        foreach ($values as $value) {
            $v = new Validator(
                new Translator(new ArrayLoader(), 'en'),
                dict['my_file' => $value],
                dict['my_file' => $rule is File ? clone $rule : $rule],
            );

            self::assertSame($result, $v->passes());

            self::assertSame(
                $result ? dict[] : dict['my_file' => $messages],
                $v->messages()->toArray(),
            );
        }
    }

    private static function fake(): FileFactory {
        return new FileFactory();
    }
}

final class ValidationImageFileRuleTestUploadedFileWithCustomImageSizeMethod
    extends UploadedFile {
    <<__Override>>
    public function isValid(): bool {
        return true;
    }

    <<__Override>>
    public function guessExtension(): string {
        return 'png';
    }

    <<__Override>>
    public function dimensions(): ?(int, int) {
        return tuple(200, 200);
    }
}

<<__EntryPoint>>
async function laravel_validation_image_file_rule_test(): Awaitable<void> {
    await (new ValidationImageFileRuleTest())->run();
}
