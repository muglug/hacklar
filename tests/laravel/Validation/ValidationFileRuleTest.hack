namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\Testing\{File as FakeFile, FileFactory};
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, RuleSet, Validator};
use type Illuminate\Validation\Rules\File;

/**
 * Port of laravel/framework tests/Validation/ValidationFileRuleTest.php.
 *
 * UploadedFile::fake() is a FileFactory here. The fixtures are copied to
 * Fixtures/. Sizes are kilobyte ints, so testItCanSetDefaultUsing's
 * 1.5 * 1024 is 1536. Left out: testMacro (macros are not ported) and
 * testItUsesTheCorrectValidationMessageForFile (Illuminate\Http\File, a
 * plain file value, is not ported).
 */
final class ValidationFileRuleTest extends TestCase {
    public function testBasic(): void {
        $this->fails(File::default(), 'foo', vec['validation.file']);

        $this->passes(File::default(), self::fake()->create('foo.bar'));

        $this->passes(File::default(), null);
    }

    public function testSingleMimetype(): void {
        $this->fails(
            File::types('text/plain'),
            self::png(),
            vec['validation.mimetypes'],
        );

        $this->passes(File::types('image/png'), self::png());
    }

    public function testMultipleMimeTypes(): void {
        $this->fails(
            File::types(vec['text/plain', 'image/jpeg']),
            self::png(),
            vec['validation.mimetypes'],
        );

        $this->passes(File::types(vec['text/plain', 'image/png']), self::png());
    }

    public function testSingleMime(): void {
        $this->fails(File::types('txt'), self::png(), vec['validation.mimes']);

        $this->passes(File::types('png'), self::png());
    }

    public function testMultipleMimes(): void {
        $this->fails(
            File::types(vec['png', 'jpg', 'jpeg', 'svg']),
            self::fake()->createWithContent('foo.txt', 'Hello World!'),
            vec['validation.mimes'],
        );

        $this->passes(
            File::types(vec['png', 'jpg', 'jpeg', 'svg']),
            vec[
                self::png(),
                self::fake()->createWithContent(
                    'foo.svg',
                    \file_get_contents(__DIR__.'/Fixtures/image.svg') as string,
                ),
            ],
        );
    }

    public function testMixOfMimetypesAndMimes(): void {
        $this->fails(
            File::types(vec['png', 'image/png']),
            self::fake()->createWithContent('foo.txt', 'Hello World!'),
            vec['validation.mimetypes', 'validation.mimes'],
        );

        $this->passes(File::types(vec['png', 'image/png']), self::png());
    }

    public function testSingleExtension(): void {
        $this->fails(
            File::default()->extensions('png'),
            self::png('foo'),
            vec['validation.extensions'],
        );

        $this->fails(
            File::default()->extensions('png'),
            self::png('foo.jpg'),
            vec['validation.extensions'],
        );

        $this->fails(
            File::default()->extensions('jpeg'),
            self::png('foo.jpg'),
            vec['validation.extensions'],
        );

        $this->passes(File::default()->extensions('png'), self::png());
    }

    public function testMultipleExtensions(): void {
        $this->fails(
            File::default()->extensions(vec['png', 'jpeg', 'jpg']),
            self::png('foo'),
            vec['validation.extensions'],
        );

        $this->fails(
            File::default()->extensions(vec['png', 'jpeg']),
            self::png('foo.jpg'),
            vec['validation.extensions'],
        );

        $this->passes(
            File::default()->extensions(vec['png', 'jpeg', 'jpg']),
            self::png(),
        );
    }

    public function testImage(): void {
        $this->fails(
            File::image(),
            self::fake()->createWithContent('foo.txt', 'Hello World!'),
            vec['validation.image'],
        );

        $this->passes(File::image(), self::fake()->image('foo.png'));
    }

    public function testImageFailsOnSvgByDefault(): void {
        $maliciousSvgFileWithXSS = self::fake()->createWithContent(
            'foo.svg',
            <<<'XML'
<svg xmlns="http://www.w3.org/2000/svg" width="383" height="97" viewBox="0 0 383 97">
    <text x="10" y="50" font-size="30" fill="black">XSS Logo</text>
    <script>alert('XSS');</script>
</svg>
XML
        );

        $this->fails(
            File::image(),
            $maliciousSvgFileWithXSS,
            vec['validation.image'],
        );
        $this->fails(
            Rule::imageFile(),
            $maliciousSvgFileWithXSS,
            vec['validation.image'],
        );

        $this->passes(File::image(true), $maliciousSvgFileWithXSS);
        $this->passes(Rule::imageFile(true), $maliciousSvgFileWithXSS);
    }

    public function testSize(): void {
        $this->fails(
            File::default()->size(1024),
            vec[
                self::fake()->create('foo.txt', 1025),
                self::fake()->create('foo.txt', 1023),
            ],
            vec['validation.size.file'],
        );

        $this->passes(
            File::default()->size(1024),
            self::fake()->create('foo.txt', 1024),
        );
    }

    public function testBetween(): void {
        $this->fails(
            File::default()->between(1024, 2048),
            vec[
                self::fake()->create('foo.txt', 1023),
                self::fake()->create('foo.txt', 2049),
            ],
            vec['validation.between.file'],
        );

        $this->passes(
            File::default()->between(1024, 2048),
            vec[
                self::fake()->create('foo.txt', 1024),
                self::fake()->create('foo.txt', 2048),
                self::fake()->create('foo.txt', 1025),
                self::fake()->create('foo.txt', 2047),
            ],
        );
    }

    public function testMin(): void {
        $this->fails(
            File::default()->min(1024),
            self::fake()->create('foo.txt', 1023),
            vec['validation.min.file'],
        );

        $this->passes(
            File::default()->min(1024),
            vec[
                self::fake()->create('foo.txt', 1024),
                self::fake()->create('foo.txt', 1025),
                self::fake()->create('foo.txt', 2048),
            ],
        );
    }

    public function testMinWithHumanReadableSize(): void {
        $this->fails(
            File::default()->min('1024kb'),
            self::fake()->create('foo.txt', 1023),
            vec['validation.min.file'],
        );

        $this->passes(
            File::default()->min('1024kb'),
            vec[
                self::fake()->create('foo.txt', 1024),
                self::fake()->create('foo.txt', 1025),
                self::fake()->create('foo.txt', 2048),
            ],
        );
    }

    public function testMax(): void {
        $this->fails(
            File::default()->max(1024),
            self::fake()->create('foo.txt', 1025),
            vec['validation.max.file'],
        );

        $this->passes(
            File::default()->max(1024),
            vec[
                self::fake()->create('foo.txt', 1024),
                self::fake()->create('foo.txt', 1023),
                self::fake()->create('foo.txt', 512),
            ],
        );
    }

    public function testMaxWithHumanReadableSize(): void {
        $this->fails(
            File::default()->max('1024kb'),
            self::fake()->create('foo.txt', 1025),
            vec['validation.max.file'],
        );

        $this->passes(
            File::default()->max('1024kb'),
            vec[
                self::fake()->create('foo.txt', 1024),
                self::fake()->create('foo.txt', 1023),
                self::fake()->create('foo.txt', 512),
            ],
        );
    }

    public function testMaxWithHumanReadableSizeAndMultipleValue(): void {
        $this->fails(
            File::default()->max('1mb'),
            self::fake()->create('foo.txt', 1025),
            vec['validation.max.file'],
        );

        $this->passes(
            File::default()->max('1mb'),
            vec[
                self::fake()->create('foo.txt', 1000),
                self::fake()->create('foo.txt', 999),
                self::fake()->create('foo.txt', 512),
            ],
        );
    }

    public function testEncoding(): void {
        // ASCII file containing UTF-8.
        $this->fails(
            File::default()->encoding('ascii'),
            self::fake()->createWithContent('foo.txt', '✌️'),
            vec['validation.encoding'],
        );

        // UTF-8 file containing invalid UTF-8 byte sequence.
        $this->fails(
            File::default()->encoding('utf-8'),
            self::fake()->createWithContent('foo.txt', "\xf0\x28\x8c\x28"),
            vec['validation.encoding'],
        );

        $this->passes(
            File::default()->encoding('utf-8'),
            self::fake()->createWithContent('foo.txt', '✌️'),
        );

        $this->passes(
            File::default()->encoding('utf-8'),
            vec[
                self::fake()->createWithContent('foo-1.txt', '✌️'),
                self::fake()->createWithContent('foo-2.txt', '👍'),
            ],
        );
    }

    public function testEncodingWithInvalidParameter(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $this->fails(
                File::default()->encoding('FOOBAR'),
                self::fake()->createWithContent('foo.txt', ''),
                vec['validation.encoding'],
            ),
            'Validation rule encoding parameter [FOOBAR] is not a valid encoding.',
        );
    }

    public function testItCanSetDefaultUsing(): void {
        self::assertInstanceOf(File::class, File::default());

        File::defaults(() ==> File::types('txt')->max(12 * 1024));

        $this->fails(
            File::default(),
            self::fake()->create('foo.png', 13 * 1024),
            vec['validation.mimes', 'validation.max.file'],
        );

        File::defaults(File::image()->between(1024, 2048));

        $this->passes(File::default(), self::fake()->create('foo.png', 1536));
    }

    public function testFileSizeConversionWithDifferentUnits(): void {
        $this->passes(
            File::image()->size('5MB'),
            self::fake()->create('foo.png', 5000),
        );

        $this->passes(
            File::image()->size(' 2gb '),
            self::fake()->create('foo.png', 2 * 1000000),
        );

        $this->passes(
            File::image()->size('1Tb'),
            self::fake()->create('foo.png', 1000000000),
        );

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> File::image()->size('10xyz'),
        );
    }

    <<__Override>>
    protected function tearDown(): void {
        File::$defaultCallback = null;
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

    private static function png(string $name = 'foo.png'): FakeFile {
        return self::fake()->createWithContent(
            $name,
            \file_get_contents(__DIR__.'/Fixtures/image.png') as string,
        );
    }
}

<<__EntryPoint>>
async function laravel_validation_file_rule_test(): Awaitable<void> {
    await (new ValidationFileRuleTest())->run();
}
