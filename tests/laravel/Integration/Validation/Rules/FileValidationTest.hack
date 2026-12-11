namespace Hacklar\Test\Laravel\Integration\Validation\Rules;

use namespace HH\Lib\{C, Str};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Http\Testing\FileFactory;
use type Illuminate\Validation\{Rule, Validator};
use type Illuminate\Validation\Rules\File;

/**
 * Port of laravel/framework
 * tests/Integration/Validation/Rules/FileValidationTest.php.
 *
 * Validator::make() is a Validator with the default (English) translator,
 * UploadedFile::fake() is a FileFactory, and #[TestWith] is a data
 * provider. __('validation.mimetypes', ...) is the English line it
 * translates to.
 */
final class FileValidationTest extends TestCase {
    public function attributes(): vec<(string)> {
        return vec[tuple('0'), tuple('.'), tuple('*'), tuple('__asterisk__')];
    }

    private static function fake(): FileFactory {
        return new FileFactory();
    }

    <<DataProvider('attributes')>>
    public function test_it_can_validate_attribute_as_array(
        string $attribute,
    ): void {
        $file = self::fake()->create('laravel.png', 1, 'image/png');
        $validator = new Validator(
            null,
            dict['files' => dict[$attribute => $file]],
            dict[
                'files.*' => vec[
                    'required',
                    File::types(vec['image/png', 'image/jpeg']),
                ],
            ],
        );

        self::assertTrue($validator->passes());
    }

    <<DataProvider('attributes')>>
    public function test_it_can_validate_attribute_as_array_when_validation_should_fails(
        string $attribute,
    ): void {
        $file = self::fake()->create('laravel.php', 1, 'image/php');
        $mimes = vec['image/png', 'image/jpeg'];
        $validator = new Validator(
            null,
            dict['files' => dict[$attribute => $file]],
            dict['files.*' => vec['required', File::types($mimes)]],
        );

        self::assertFalse($validator->passes());
        self::assertSame(
            vec[
                Str\format(
                    'The files.%s field must be a file of type: %s.',
                    Str\replace($attribute, '_', ' '),
                    Str\join($mimes, ', '),
                ),
            ],
            $validator->messages()->all(),
        );
    }

    public function test_file_custom_validation_messages(): void {
        $validator = new Validator(
            null,
            dict[
                'one' => self::fake()->create('photo', 1000),
                'two' => 'not-a-file',
            ],
            dict[
                'one' => vec[File::default()->max(50)],
                'two' => vec[File::default()->max(50)],
            ],
            dict[
                'one.max' => 'File one is too large',
                'one.file' => 'File one is not a file',
                'two.max' => 'File two is too large',
                'two.file' => 'File two is not a file',
            ],
        );

        self::assertTrue($validator->fails());
        self::assertSame(
            vec['File one is too large', 'File two is not a file'],
            $validator->messages()->all(),
        );
    }

    private static function assertOnlyMessage(
        mixed $value,
        File $rule,
        string $key,
        string $message,
    ): void {
        $attribute = Str\split($key, '.')[0];
        $validator = new Validator(
            null,
            dict[$attribute => $value],
            dict[$attribute => vec[$rule]],
            dict[$key => $message],
        );

        self::assertTrue($validator->fails());
        self::assertSame(vec[$message], $validator->messages()->all());
    }

    public function test_file_mimes_custom_validation_messages(): void {
        self::assertOnlyMessage(
            self::fake()->create('file.pdf'),
            File::types(vec['jpg', 'png']),
            'document.mimes',
            'Wrong file type',
        );
    }

    public function test_file_min_size_custom_validation_messages(): void {
        self::assertOnlyMessage(
            self::fake()->create('small.pdf', 50),
            File::types(vec['pdf'])->min(100),
            'upload.min',
            'File too small',
        );
    }

    public function test_file_max_size_custom_validation_messages(): void {
        self::assertOnlyMessage(
            self::fake()->create('large.pdf', 2000),
            File::types(vec['pdf'])->max(1024),
            'upload.max',
            'File exceeds limit',
        );
    }

    public function test_file_dimension_custom_validation_messages(): void {
        self::assertOnlyMessage(
            self::fake()->image('foo.jpg', 100, 100),
            File::image()->dimensions(
                Rule::dimensions()->width(50)->height(50),
            ),
            'image.dimensions',
            'Invalid dimensions',
        );
    }

    public function test_file_between_custom_validation_messages(): void {
        self::assertOnlyMessage(
            self::fake()->create('foo.pdf', 10),
            File::types(vec['pdf'])->between(100, 1000),
            'file.between',
            'Size out of range',
        );
    }

    public function test_image_custom_validation_messages(): void {
        self::assertOnlyMessage(
            self::fake()->create('foo.txt'),
            File::image(),
            'avatar.image',
            'Not an image',
        );
    }

    public function test_file_multiple_custom_validation_messages(): void {
        $validator = new Validator(
            null,
            dict['photo' => self::fake()->create('foo.pdf', 5000)],
            dict['photo' => vec[File::types(vec['jpg', 'png'])->max(1024)]],
            dict[
                'photo.mimes' => 'Invalid type',
                'photo.max' => 'Too large',
            ],
        );

        self::assertTrue($validator->fails());
        $messages = $validator->messages()->all();
        self::assertTrue(C\contains($messages, 'Invalid type'));
        self::assertTrue(C\contains($messages, 'Too large'));
    }

    public function test_file_size_custom_validation_messages(): void {
        self::assertOnlyMessage(
            self::fake()->create('doc.pdf', 500),
            File::types(vec['pdf'])->size(100),
            'file.size',
            'File must be exactly 100KB',
        );
    }

    public function test_file_extensions_custom_validation_messages(): void {
        self::assertOnlyMessage(
            self::fake()->create('foo.pdf'),
            File::default()->extensions(vec['txt', 'doc']),
            'file.extensions',
            'Invalid file extension',
        );
    }

    public function test_file_encoding_custom_validation_messages(): void {
        self::assertOnlyMessage(
            self::fake()->createWithContent('foo.txt', "\xf0\x28\x8c\x28"),
            File::types(vec['txt'])->encoding('UTF-8'),
            'file.encoding',
            'Invalid file encoding',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_validation_rules_file_validation_test(
): Awaitable<void> {
    await (new FileValidationTest())->run();
}
