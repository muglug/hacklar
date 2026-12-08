namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Support\{Collection, HtmlString, Str, Stringable, Uri};
use namespace HH\Lib\Str as HStr;

/**
 * Port of laravel/framework tests/Support/SupportStringableTest.php.
 *
 * Left out, with the Stringable methods they cover:
 * - testMarkdown, testInlineMarkdown: CommonMark is not ported.
 * - testDump: dump() needs VarDumper.
 *
 * toDate() returns a DateTimeImmutable, so testToDate compares timestamps
 * and dates under a UTC default zone, and testToDateThrowsException
 * expects an InvalidArgumentException; testArrayAccess calls offsetGet and
 * offsetExists, and adds offsetSet, negative offsets and offsetUnset; testEncryptAndDecrypt swaps an Encrypter into the Crypt
 * facade.
 *
 * Within ported tests: (string) casts are toString(); null and numeric
 * arguments, which Hack's types reject, are passed as the strings
 * Laravel casts them to (so testIsJson's and testIsBlank's null cases,
 * which repeat their '' cases, are dropped); StringableObjectStub values
 * are their strings; collect() is a Collection; str() is Str::of();
 * assertInstanceOf checks, which the return types guarantee, are
 * dropped; Laravel's false results (charAt,
 * position) are null; the ->value property is
 * value(); testCharAt's mistaken charAt('Привет, мир!', 100) is
 * charAt(100); testHash's xxh3, which HHVM lacks, is md5 and sha1;
 * when-callbacks returning plain strings return
 * Str::of() of them, and the empty callback in testWhenEmpty returns
 * null; the indented heredoc is written out.
 */
final class SupportStringableTest extends TestCase {
    private function stringable(string $string = ''): Stringable {
        return new Stringable($string);
    }

    public function testClassBasename(): void {
        self::assertSame(
            'SupportStringableTest',
            $this->stringable(nameof SupportStringableTest)
                ->classBasename()
                ->toString(),
        );
    }

    public function testIsAscii(): void {
        self::assertTrue($this->stringable('A')->isAscii());
        self::assertFalse($this->stringable('ù')->isAscii());
    }

    public function testIsUrl(): void {
        self::assertTrue($this->stringable('https://laravel.com')->isUrl());
        self::assertTrue(
            $this->stringable('https://laravel.com')->isUrl(vec['https']),
        );

        self::assertFalse($this->stringable('invalid url')->isUrl());
        self::assertFalse(
            $this->stringable('https://laravel.com')->isUrl(vec['http']),
        );
    }

    public function testIsUuid(): void {
        self::assertTrue(
            $this->stringable('2cdc7039-65a6-4ac7-8e5d-d554a98e7b15')->isUuid(),
        );
        self::assertTrue(
            $this->stringable('2cdc7039-65a6-4ac7-8e5d-d554a98e7b15')
                ->isUuid(4),
        );

        self::assertFalse(
            $this->stringable('2cdc7039-65a6-4ac7-8e5d-d554a98')->isUuid(),
        );
        self::assertFalse(
            $this->stringable('2cdc7039-65a6-4ac7-8e5d-d554a98e7b15')
                ->isUuid(7),
        );
    }

    public function testIsUlid(): void {
        self::assertTrue(
            $this->stringable('01GJSNW9MAF792C0XYY8RX6QFT')->isUlid(),
        );
        self::assertFalse(
            $this->stringable('01GJSNW9MAF-792C0XYY8RX6ssssss-QFT')->isUlid(),
        );
    }

    public function testIsJson(): void {
        self::assertTrue($this->stringable('1')->isJson());
        self::assertTrue($this->stringable('[1,2,3]')->isJson());
        self::assertTrue($this->stringable('[1,   2,   3]')->isJson());
        self::assertTrue(
            $this->stringable('{"first": "John", "last": "Doe"}')->isJson(),
        );
        self::assertTrue(
            $this->stringable(
                '[{"first": "John", "last": "Doe"}, {"first": "Jane", "last": "Doe"}]',
            )
                ->isJson(),
        );

        self::assertFalse($this->stringable('1,')->isJson());
        self::assertFalse($this->stringable('[1,2,3')->isJson());
        self::assertFalse($this->stringable('[1,   2   3]')->isJson());
        self::assertFalse($this->stringable('{first: "John"}')->isJson());
        self::assertFalse(
            $this->stringable('[{first: "John"}, {first: "Jane"}]')->isJson(),
        );
        self::assertFalse($this->stringable('')->isJson());
    }

    public function testIsMatch(): void {
        $s = $this->stringable('Hello, Laravel!');
        self::assertTrue($s->isMatch('/.*,.*!/'));
        self::assertTrue($s->isMatch('/^.*$(.*)/'));
        self::assertTrue($s->isMatch('/laravel/i'));
        self::assertTrue($s->isMatch('/^(.*(.*(.*)))/'));

        self::assertFalse($s->isMatch('/H.o/'));
        self::assertFalse($s->isMatch('/^laravel!/i'));
        self::assertFalse($s->isMatch('/laravel!(.*)/'));
        self::assertFalse($s->isMatch('/^[a-zA-Z,!]+$/'));

        self::assertTrue($s->isMatch(vec['/.*,.*!/', '/H.o/']));
        self::assertTrue($s->isMatch(vec['/^laravel!/i', '/^.*$(.*)/']));
        self::assertTrue($s->isMatch(vec['/laravel/i', '/laravel!(.*)/']));
        self::assertTrue(
            $s->isMatch(vec['/^[a-zA-Z,!]+$/', '/^(.*(.*(.*)))/']),
        );
    }

    public function testIsEmpty(): void {
        self::assertTrue($this->stringable('')->isEmpty());
        self::assertFalse($this->stringable('A')->isEmpty());
        self::assertFalse($this->stringable('0')->isEmpty());
    }

    public function testIsNotEmpty(): void {
        self::assertFalse($this->stringable('')->isNotEmpty());
        self::assertTrue($this->stringable('A')->isNotEmpty());
    }

    public function testIsBlank(): void {
        self::assertTrue($this->stringable('')->isBlank());
        self::assertTrue($this->stringable('   ')->isBlank());
        self::assertTrue($this->stringable("\t\n\r\0\x0B")->isBlank());
        self::assertTrue(Str::of('<p>   </p>')->stripTags()->isBlank());

        self::assertFalse($this->stringable('A')->isBlank());
        self::assertFalse($this->stringable('0')->isBlank());
        self::assertFalse($this->stringable("\u{00A0}")->isBlank());
        self::assertFalse($this->stringable("\u{200B}")->isBlank());
    }

    public function testIsNotBlank(): void {
        self::assertFalse($this->stringable('')->isNotBlank());
        self::assertFalse($this->stringable('   ')->isNotBlank());
        self::assertFalse($this->stringable("\t\n\r\0\x0B")->isNotBlank());
        self::assertFalse(Str::of('<p>   </p>')->stripTags()->isNotBlank());

        self::assertTrue($this->stringable('A')->isNotBlank());
        self::assertTrue($this->stringable('0')->isNotBlank());
        self::assertTrue($this->stringable("\u{00A0}")->isNotBlank());
        self::assertTrue($this->stringable("\u{200B}")->isNotBlank());
        self::assertTrue(Str::of('<p>Hello</p>')->stripTags()->isNotBlank());
    }

    public function testCounted(): void {
        self::assertSame(
            '1 order',
            $this->stringable('order')->counted(1)->toString(),
        );
        self::assertSame(
            '2 orders',
            $this->stringable('order')->counted(2)->toString(),
        );
        self::assertSame(
            '0 orders',
            $this->stringable('order')->counted(0)->toString(),
        );
        self::assertSame(
            '1,000 orders',
            $this->stringable('order')->counted(1000)->toString(),
        );
        self::assertSame(
            '1 order',
            $this->stringable('order')->counted(vec['a'])->toString(),
        );
        self::assertSame(
            '2 orders',
            $this->stringable('order')->counted(vec['a', 'b'])->toString(),
        );
    }

    public function testPluralStudly(): void {
        self::assertSame(
            'LaraCon',
            $this->stringable('LaraCon')->pluralStudly(1)->toString(),
        );
        self::assertSame(
            'LaraCons',
            $this->stringable('LaraCon')->pluralStudly(2)->toString(),
        );
        self::assertSame(
            'LaraCon',
            $this->stringable('LaraCon')->pluralStudly(-1)->toString(),
        );
        self::assertSame(
            'LaraCons',
            $this->stringable('LaraCon')->pluralStudly(-2)->toString(),
        );
    }

    public function testPluralPascal(): void {
        self::assertSame(
            'LaraCons',
            $this->stringable('LaraCon')->pluralPascal(2)->toString(),
        );
        self::assertSame(
            'LaraCon',
            $this->stringable('LaraCon')->pluralPascal(1)->toString(),
        );
        self::assertSame(
            'LaraCons',
            $this->stringable('LaraCon')->pluralPascal(-2)->toString(),
        );
        self::assertSame(
            'LaraCon',
            $this->stringable('LaraCon')->pluralPascal(-1)->toString(),
        );
    }

    public function testMatch(): void {
        $stringable = $this->stringable('foo bar');

        self::assertSame('bar', $stringable->match('/bar/')->toString());
        self::assertSame('bar', $stringable->match('/foo (.*)/')->toString());
        self::assertTrue($stringable->match('/nothing/')->isEmpty());

        self::assertSame(
            vec['bar', 'bar'],
            vec($this->stringable('bar foo bar')->matchAll('/bar/')->all()),
        );

        $stringable = $this->stringable('bar fun bar fly');

        self::assertSame(
            vec['un', 'ly'],
            vec($stringable->matchAll('/f(\w*)/')->all()),
        );
        self::assertTrue($stringable->matchAll('/nothing/')->isEmpty());
    }

    public function testTake(): void {
        self::assertSame(
            'ab',
            $this->stringable('abcdef')->take(2)->toString(),
        );
        self::assertSame(
            'ef',
            $this->stringable('abcdef')->take(-2)->toString(),
        );
    }

    public function testTest(): void {
        $stringable = $this->stringable('foo bar');

        self::assertTrue($stringable->test('/bar/'));
        self::assertTrue($stringable->test('/foo (.*)/'));
    }

    public function testTrim(): void {
        self::assertSame('foo', $this->stringable(' foo ')->trim()->toString());
    }

    public function testLtrim(): void {
        self::assertSame(
            'foo ',
            $this->stringable(' foo ')->ltrim()->toString(),
        );
    }

    public function testRtrim(): void {
        self::assertSame(
            ' foo',
            $this->stringable(' foo ')->rtrim()->toString(),
        );
    }

    public function testCanBeLimitedByWords(): void {
        self::assertSame(
            'Taylor...',
            $this->stringable('Taylor Otwell')->words(1)->toString(),
        );
        self::assertSame(
            'Taylor___',
            $this->stringable('Taylor Otwell')->words(1, '___')->toString(),
        );
        self::assertSame(
            'Taylor Otwell',
            $this->stringable('Taylor Otwell')->words(3)->toString(),
        );
    }

    public function testUcwords(): void {
        self::assertSame(
            'Laravel',
            $this->stringable('laravel')->ucwords()->toString(),
        );
        self::assertSame(
            'Laravel Framework',
            $this->stringable('laravel framework')->ucwords()->toString(),
        );
        self::assertSame(
            'Laravel-Framework',
            $this->stringable('laravel-framework')->ucwords('-')->toString(),
        );
        self::assertSame(
            'Мама',
            $this->stringable('мама')->ucwords()->toString(),
        );
        self::assertSame(
            'Мама Мыла Раму',
            $this->stringable('мама мыла раму')
                ->ucwords()
                ->toString(),
        );
        self::assertSame(
            'JJ Watt',
            $this->stringable('JJ watt')->ucwords()->toString(),
        );
    }

    public function testUnless(): void {
        self::assertSame(
            'unless false',
            $this->stringable('unless')
                ->unless(false, ($stringable, $_value) ==> {
                    return $stringable->append(' false');
                })
                ->toString(),
        );

        self::assertSame(
            'unless true fallbacks to default',
            $this->stringable('unless')
                ->unless(
                    true,
                    ($stringable, $value) ==> {
                        return $stringable->append($value as string);
                    },
                    ($stringable, $_value) ==> {
                        return
                            $stringable->append(' true fallbacks to default');
                    },
                )
                ->toString(),
        );
    }

    public function testWhenContains(): void {
        self::assertSame(
            'Tony Stark',
            $this->stringable('stark')
                ->whenContains(
                    'tar',
                    $stringable ==> $stringable->prepend('Tony ')->title(),
                    $stringable ==> $stringable->prepend('Arno ')->title(),
                )
                ->toString(),
        );

        self::assertSame(
            'stark',
            $this->stringable('stark')
                ->whenContains(
                    'xxx',
                    $stringable ==> $stringable->prepend('Tony ')->title(),
                )
                ->toString(),
        );

        self::assertSame(
            'Arno Stark',
            $this->stringable('stark')
                ->whenContains(
                    'xxx',
                    $stringable ==> $stringable->prepend('Tony ')->title(),
                    $stringable ==> $stringable->prepend('Arno ')->title(),
                )
                ->toString(),
        );
    }

    public function testWhenContainsAll(): void {
        self::assertSame(
            'Tony Stark',
            $this->stringable('tony stark')
                ->whenContainsAll(
                    vec['tony', 'stark'],
                    $stringable ==> $stringable->title(),
                    $stringable ==> $stringable->studly(),
                )
                ->toString(),
        );

        self::assertSame(
            'tony stark',
            $this->stringable('tony stark')
                ->whenContainsAll(
                    vec['xxx'],
                    $stringable ==> $stringable->title(),
                )
                ->toString(),
        );

        self::assertSame(
            'TonyStark',
            $this->stringable('tony stark')
                ->whenContainsAll(
                    vec['tony', 'xxx'],
                    $stringable ==> $stringable->title(),
                    $stringable ==> $stringable->studly(),
                )
                ->toString(),
        );
    }

    public function testDedup(): void {
        self::assertSame(
            ' laravel php framework ',
            $this->stringable(' laravel   php  framework ')
                ->deduplicate()
                ->toString(),
        );
        self::assertSame(
            'what',
            $this->stringable('whaaat')->deduplicate('a')->toString(),
        );
        self::assertSame(
            '/some/odd/path/',
            $this->stringable('/some//odd//path/')
                ->deduplicate('/')
                ->toString(),
        );
        self::assertSame(
            'ムだム',
            $this->stringable('ムだだム')->deduplicate('だ')->toString(),
        );
        self::assertSame(
            ' laravel forever ',
            $this->stringable(' laravell    foreverrr  ')
                ->deduplicate(vec[' ', 'l', 'r'])
                ->toString(),
        );
    }

    public function testDirname(): void {
        self::assertSame(
            '/framework/tests',
            $this->stringable('/framework/tests/Support')
                ->dirname()
                ->toString(),
        );
        self::assertSame(
            '/framework',
            $this->stringable('/framework/tests/Support')
                ->dirname(2)
                ->toString(),
        );
        self::assertSame(
            '.',
            $this->stringable('framework')->dirname()->toString(),
        );

        self::assertSame('.', $this->stringable('.')->dirname()->toString());

        self::assertSame(
            '/',
            $this->stringable('/framework/')->dirname()->toString(),
        );
        self::assertSame('/', $this->stringable('/')->dirname()->toString());
    }

    public function testBasename(): void {
        self::assertSame(
            'Support',
            $this->stringable('/framework/tests/Support')
                ->basename()
                ->toString(),
        );
        self::assertSame(
            'Str.php',
            $this->stringable('/framework/src/Str.php')->basename()->toString(),
        );
        self::assertSame(
            'Str',
            $this->stringable('/framework/src/Str.php')
                ->basename('.php')
                ->toString(),
        );
    }

    public function testUcsplitOnStringable(): void {
        self::assertSame(
            vec['Taylor', 'Otwell'],
            vec($this->stringable('TaylorOtwell')->ucsplit()->all()),
        );
        self::assertSame(
            vec['Hello', 'From', 'Laravel'],
            vec($this->stringable('HelloFromLaravel')->ucsplit()->all()),
        );
        self::assertSame(
            vec['He_llo_', 'World'],
            vec($this->stringable('He_llo_World')->ucsplit()->all()),
        );
    }

    public function testWhenEndsWith(): void {
        self::assertSame(
            'Tony Stark',
            $this->stringable('tony stark')
                ->whenEndsWith(
                    'ark',
                    $stringable ==> $stringable->title(),
                    $stringable ==> $stringable->studly(),
                )
                ->toString(),
        );

        self::assertSame(
            'Tony Stark',
            $this->stringable('tony stark')
                ->whenEndsWith(
                    vec['kra', 'ark'],
                    $stringable ==> $stringable->title(),
                    $stringable ==> $stringable->studly(),
                )
                ->toString(),
        );

        self::assertSame(
            'tony stark',
            $this->stringable('tony stark')
                ->whenEndsWith(vec['xxx'], $stringable ==> $stringable->title())
                ->toString(),
        );

        self::assertSame(
            'TonyStark',
            $this->stringable('tony stark')
                ->whenEndsWith(
                    vec['tony', 'xxx'],
                    $stringable ==> $stringable->title(),
                    $stringable ==> $stringable->studly(),
                )
                ->toString(),
        );
    }

    public function testWhenDoesntEndWith(): void {
        self::assertSame(
            'Tony Stark',
            $this->stringable('tony stark')
                ->whenDoesntEndWith(
                    'ark',
                    $stringable ==> $stringable->studly(),
                    $stringable ==> $stringable->title(),
                )
                ->toString(),
        );

        self::assertSame(
            'Tony Stark',
            $this->stringable('tony stark')
                ->whenDoesntEndWith(
                    vec['kra', 'ark'],
                    $stringable ==> $stringable->studly(),
                    $stringable ==> $stringable->title(),
                )
                ->toString(),
        );

        self::assertSame(
            'tony stark',
            $this->stringable('tony stark')
                ->whenDoesntEndWith(vec['xxx'], $stringable ==> $stringable)
                ->toString(),
        );

        self::assertSame(
            'TonyStark',
            $this->stringable('tony stark')
                ->whenDoesntEndWith(
                    vec['tony', 'xxx'],
                    $stringable ==> $stringable->studly(),
                    $stringable ==> $stringable->title(),
                )
                ->toString(),
        );
    }

    public function testWhenExactly(): void {
        self::assertSame(
            'Nailed it...!',
            $this->stringable('Tony Stark')
                ->whenExactly(
                    'Tony Stark',
                    $_stringable ==> Str::of('Nailed it...!'),
                    $_stringable ==> Str::of('Swing and a miss...!'),
                )
                ->toString(),
        );

        self::assertSame(
            'Swing and a miss...!',
            $this->stringable('Tony Stark')
                ->whenExactly(
                    'Iron Man',
                    $_stringable ==> Str::of('Nailed it...!'),
                    $_stringable ==> Str::of('Swing and a miss...!'),
                )
                ->toString(),
        );

        self::assertSame(
            'Tony Stark',
            $this->stringable('Tony Stark')
                ->whenExactly(
                    'Iron Man',
                    $_stringable ==> Str::of('Nailed it...!'),
                )
                ->toString(),
        );
    }

    public function testWhenNotExactly(): void {
        self::assertSame(
            'Iron Man',
            $this->stringable('Tony')
                ->whenNotExactly(
                    'Tony Stark',
                    $_stringable ==> Str::of('Iron Man'),
                )
                ->toString(),
        );

        self::assertSame(
            'Swing and a miss...!',
            $this->stringable('Tony Stark')
                ->whenNotExactly(
                    'Tony Stark',
                    $_stringable ==> Str::of('Iron Man'),
                    $_stringable ==> Str::of('Swing and a miss...!'),
                )
                ->toString(),
        );
    }

    public function testWhenIs(): void {
        self::assertSame(
            'Winner: /',
            $this->stringable('/')
                ->whenIs(
                    '/',
                    $stringable ==> $stringable->prepend('Winner: '),
                    $_stringable ==> Str::of('Try again'),
                )
                ->toString(),
        );

        self::assertSame(
            '/',
            $this->stringable('/')
                ->whenIs(' /', $stringable ==> $stringable->prepend('Winner: '))
                ->toString(),
        );

        self::assertSame(
            'Try again',
            $this->stringable('/')
                ->whenIs(
                    ' /',
                    $stringable ==> $stringable->prepend('Winner: '),
                    $_stringable ==> Str::of('Try again'),
                )
                ->toString(),
        );

        self::assertSame(
            'Winner: foo/bar/baz',
            $this->stringable('foo/bar/baz')
                ->whenIs(
                    'foo/*',
                    $stringable ==> $stringable->prepend('Winner: '),
                )
                ->toString(),
        );
    }

    public function testWhenIsAscii(): void {
        self::assertSame(
            'Ascii: A',
            $this->stringable('A')
                ->whenIsAscii(
                    $stringable ==> $stringable->prepend('Ascii: '),
                    $stringable ==> $stringable->prepend('Not Ascii: '),
                )
                ->toString(),
        );

        self::assertSame(
            'ù',
            $this->stringable('ù')
                ->whenIsAscii($stringable ==> $stringable->prepend('Ascii: '))
                ->toString(),
        );

        self::assertSame(
            'Not Ascii: ù',
            $this->stringable('ù')
                ->whenIsAscii(
                    $stringable ==> $stringable->prepend('Ascii: '),
                    $stringable ==> $stringable->prepend('Not Ascii: '),
                )
                ->toString(),
        );
    }

    public function testWhenIsUuid(): void {
        self::assertSame(
            'Uuid: 2cdc7039-65a6-4ac7-8e5d-d554a98e7b15',
            $this->stringable('2cdc7039-65a6-4ac7-8e5d-d554a98e7b15')
                ->whenIsUuid(
                    $stringable ==> $stringable->prepend('Uuid: '),
                    $stringable ==> $stringable->prepend('Not Uuid: '),
                )
                ->toString(),
        );

        self::assertSame(
            '2cdc7039-65a6-4ac7-8e5d-d554a98',
            $this->stringable('2cdc7039-65a6-4ac7-8e5d-d554a98')
                ->whenIsUuid($stringable ==> $stringable->prepend('Uuid: '))
                ->toString(),
        );

        self::assertSame(
            'Not Uuid: 2cdc7039-65a6-4ac7-8e5d-d554a98',
            $this->stringable('2cdc7039-65a6-4ac7-8e5d-d554a98')
                ->whenIsUuid(
                    $stringable ==> $stringable->prepend('Uuid: '),
                    $stringable ==> $stringable->prepend('Not Uuid: '),
                )
                ->toString(),
        );
    }

    public function testWhenIsUlid(): void {
        self::assertSame(
            'Ulid: 01GJSNW9MAF792C0XYY8RX6QFT',
            $this->stringable('01GJSNW9MAF792C0XYY8RX6QFT')
                ->whenIsUlid(
                    $stringable ==> $stringable->prepend('Ulid: '),
                    $stringable ==> $stringable->prepend('Not Ulid: '),
                )
                ->toString(),
        );

        self::assertSame(
            '2cdc7039-65a6-4ac7-8e5d-d554a98',
            $this->stringable('2cdc7039-65a6-4ac7-8e5d-d554a98')
                ->whenIsUlid($stringable ==> $stringable->prepend('Ulid: '))
                ->toString(),
        );

        self::assertSame(
            'Not Ulid: ss-01GJSNW9MAF792C0XYY8RX6QFT',
            $this->stringable('ss-01GJSNW9MAF792C0XYY8RX6QFT')
                ->whenIsUlid(
                    $stringable ==> $stringable->prepend('Ulid: '),
                    $stringable ==> $stringable->prepend('Not Ulid: '),
                )
                ->toString(),
        );
    }

    public function testWhenTest(): void {
        self::assertSame(
            'Winner: foo bar',
            $this->stringable('foo bar')
                ->whenTest(
                    '/bar/',
                    $stringable ==> $stringable->prepend('Winner: '),
                    $_stringable ==> Str::of('Try again'),
                )
                ->toString(),
        );

        self::assertSame(
            'Try again',
            $this->stringable('foo bar')
                ->whenTest(
                    '/link/',
                    $stringable ==> $stringable->prepend('Winner: '),
                    $_stringable ==> Str::of('Try again'),
                )
                ->toString(),
        );

        self::assertSame(
            'foo bar',
            $this->stringable('foo bar')
                ->whenTest(
                    '/link/',
                    $stringable ==> $stringable->prepend('Winner: '),
                )
                ->toString(),
        );
    }

    public function testWhenStartsWith(): void {
        self::assertSame(
            'Tony Stark',
            $this->stringable('tony stark')
                ->whenStartsWith(
                    'ton',
                    $stringable ==> $stringable->title(),
                    $stringable ==> $stringable->studly(),
                )
                ->toString(),
        );

        self::assertSame(
            'Tony Stark',
            $this->stringable('tony stark')
                ->whenStartsWith(
                    vec['ton', 'not'],
                    $stringable ==> $stringable->title(),
                    $stringable ==> $stringable->studly(),
                )
                ->toString(),
        );

        self::assertSame(
            'tony stark',
            $this->stringable('tony stark')
                ->whenStartsWith(
                    vec['xxx'],
                    $stringable ==> $stringable->title(),
                )
                ->toString(),
        );

        self::assertSame(
            'Tony Stark',
            $this->stringable('tony stark')
                ->whenStartsWith(
                    vec['tony', 'xxx'],
                    $stringable ==> $stringable->title(),
                    $stringable ==> $stringable->studly(),
                )
                ->toString(),
        );
    }

    public function testWhenDoesntStartWith(): void {
        self::assertSame(
            'Tony Stark',
            $this->stringable('tony stark')
                ->whenDoesntStartWith(
                    'ton',
                    $stringable ==> $stringable->studly(),
                    $stringable ==> $stringable->title(),
                )
                ->toString(),
        );

        self::assertSame(
            'Tony Stark',
            $this->stringable('tony stark')
                ->whenDoesntStartWith(
                    vec['ton', 'not'],
                    $stringable ==> $stringable->studly(),
                    $stringable ==> $stringable->title(),
                )
                ->toString(),
        );

        self::assertSame(
            'tony stark',
            $this->stringable('tony stark')
                ->whenDoesntStartWith(vec['xxx'], $stringable ==> $stringable)
                ->toString(),
        );

        self::assertSame(
            'Tony Stark',
            $this->stringable('tony stark')
                ->whenDoesntStartWith(
                    vec['tony', 'xxx'],
                    $stringable ==> $stringable->studly(),
                    $stringable ==> $stringable->title(),
                )
                ->toString(),
        );
    }

    public function testWhenEmpty(): void {
        $stringable = $this->stringable();
        self::assertSame($stringable, $stringable->whenEmpty($_ ==> null));

        self::assertSame(
            'empty',
            $this->stringable()->whenEmpty($_ ==> Str::of('empty'))->toString(),
        );

        self::assertSame(
            'not-empty',
            $this->stringable('not-empty')
                ->whenEmpty($_ ==> Str::of('empty'))
                ->toString(),
        );
    }

    public function testWhenNotEmpty(): void {
        $stringable = $this->stringable();
        self::assertSame(
            $stringable,
            $stringable->whenNotEmpty($s ==> Str::of($s->toString().'.')),
        );

        self::assertSame(
            '',
            $this->stringable()
                ->whenNotEmpty($s ==> Str::of($s->toString().'.'))
                ->toString(),
        );

        self::assertSame(
            'Not empty.',
            $this->stringable('Not empty')
                ->whenNotEmpty($s ==> Str::of($s->toString().'.'))
                ->toString(),
        );
    }

    public function testWhenFalse(): void {
        self::assertSame(
            'when',
            $this->stringable('when')
                ->when(false, ($stringable, $value) ==> {
                    return $stringable->append($value as string)
                        ->append('false');
                })
                ->toString(),
        );

        self::assertSame(
            'when false fallbacks to default',
            $this->stringable('when false ')
                ->when(
                    false,
                    ($stringable, $value) ==>
                        $stringable->append($value as string),
                    ($stringable, $_value) ==>
                        $stringable->append('fallbacks to default'),
                )
                ->toString(),
        );
    }

    public function testWhenTrue(): void {
        self::assertSame(
            'when true',
            $this->stringable('when ')
                ->when(true, ($stringable, $_value) ==> {
                    return $stringable->append('true');
                })
                ->toString(),
        );

        self::assertSame(
            'gets a value from if',
            $this->stringable('gets a value ')
                ->when(
                    'from if',
                    ($stringable, $value) ==>
                        $stringable->append($value as string),
                    ($stringable, $_value) ==>
                        $stringable->append('fallbacks to default'),
                )
                ->toString(),
        );
    }

    public function testUnlessTruthy(): void {
        self::assertSame(
            'unless',
            $this->stringable('unless')
                ->unless(1, ($stringable, $value) ==> {
                    return $stringable->append((string)($value as int))
                        ->append('true');
                })
                ->toString(),
        );

        self::assertSame(
            'unless true fallbacks to default with value 1',
            $this->stringable('unless true ')
                ->unless(
                    1,
                    ($stringable, $value) ==>
                        $stringable->append((string)($value as int)),
                    ($stringable, $value) ==> $stringable
                        ->append('fallbacks to default with value ')
                        ->append((string)($value as int)),
                )
                ->toString(),
        );
    }

    public function testUnlessFalsy(): void {
        self::assertSame(
            'unless 0',
            $this->stringable('unless ')
                ->unless(0, ($stringable, $value) ==> {
                    return $stringable->append((string)($value as int));
                })
                ->toString(),
        );

        self::assertSame(
            'gets the value 0',
            $this->stringable('gets the value ')
                ->unless(
                    0,
                    ($stringable, $value) ==>
                        $stringable->append((string)($value as int)),
                    ($stringable, $_value) ==>
                        $stringable->append('fallbacks to default'),
                )
                ->toString(),
        );
    }

    public function testTrimmedOnlyWhereNecessary(): void {
        self::assertSame(
            ' Taylor Otwell ',
            $this->stringable(' Taylor Otwell ')->words(3)->toString(),
        );
        self::assertSame(
            ' Taylor...',
            $this->stringable(' Taylor Otwell ')->words(1)->toString(),
        );
    }

    public function testTitle(): void {
        self::assertSame(
            'Jefferson Costella',
            $this->stringable('jefferson costella')->title()->toString(),
        );
        self::assertSame(
            'Jefferson Costella',
            $this->stringable('jefFErson coSTella')->title()->toString(),
        );
    }

    public function testHeadline(): void {
        self::assertSame(
            'Jefferson Costella',
            $this->stringable('jefferson costella')->headline()->toString(),
        );
        self::assertSame(
            'Laravel Php Framework',
            $this->stringable('laravel_php_framework')->headline()->toString(),
        );
        self::assertSame(
            'Foo Bar Baz',
            $this->stringable('foo-barBaz')->headline()->toString(),
        );
    }

    public function testApa(): void {
        self::assertSame(
            'Back to the Future',
            $this->stringable('back to the future')->apa()->toString(),
        );
        self::assertSame(
            'Self-Report',
            $this->stringable('self-report')->apa()->toString(),
        );
    }

    public function testLcfirst(): void {
        self::assertSame(
            'laravel',
            $this->stringable('Laravel')->lcfirst()->toString(),
        );
        self::assertSame(
            'laravel framework',
            $this->stringable('Laravel framework')->lcfirst()->toString(),
        );
    }

    public function testUcfirst(): void {
        self::assertSame(
            'Laravel',
            $this->stringable('laravel')->ucfirst()->toString(),
        );
        self::assertSame(
            'Laravel framework',
            $this->stringable('laravel framework')->ucfirst()->toString(),
        );
    }

    public function testConvertCase(): void {
        self::assertSame(
            'HELLO',
            $this->stringable('hello')->convertCase(\MB_CASE_UPPER)->toString(),
        );
        self::assertSame(
            'hello',
            $this->stringable('HELLO')->convertCase(\MB_CASE_LOWER)->toString(),
        );
    }

    public function testWordWrap(): void {
        self::assertSame(
            'Hello<br />World',
            $this->stringable('Hello World')->wordWrap(3, '<br />')->toString(),
        );
        self::assertSame(
            'Hel<br />lo<br />Wor<br />ld',
            $this->stringable('Hello World')
                ->wordWrap(3, '<br />', true)
                ->toString(),
        );
    }

    public function testWithoutWordsDoesntProduceError(): void {
        $nbsp = \chr(0xC2).\chr(0xA0);
        self::assertSame(' ', $this->stringable(' ')->words()->toString());
        self::assertEquals(
            $nbsp,
            $this->stringable($nbsp)->words()->toString(),
        );
    }

    public function testNewLine(): void {
        self::assertSame(
            'Laravel'.\PHP_EOL,
            $this->stringable('Laravel')->newLine()->toString(),
        );
        self::assertSame(
            'foo'.\PHP_EOL.\PHP_EOL.'bar',
            $this->stringable('foo')->newLine(2)->append('bar')->toString(),
        );
    }

    public function testStartsWith(): void {
        self::assertTrue($this->stringable('jason')->startsWith('jas'));
        self::assertTrue($this->stringable('jason')->startsWith('jason'));
        self::assertTrue($this->stringable('jason')->startsWith(vec['jas']));
        self::assertTrue(
            $this->stringable('jason')->startsWith(vec['day', 'jas']),
        );
        self::assertTrue(
            $this->stringable('jason')
                ->startsWith(new Collection(vec['day', 'jas'])),
        );
        self::assertFalse($this->stringable('jason')->startsWith('day'));
        self::assertFalse($this->stringable('jason')->startsWith(vec['day']));
        self::assertFalse($this->stringable('jason')->startsWith(''));
        self::assertFalse($this->stringable('jason')->startsWith(vec['']));
        self::assertFalse($this->stringable('0123')->startsWith(vec['']));
        self::assertTrue($this->stringable('0123')->startsWith('0'));
        self::assertFalse($this->stringable('jason')->startsWith('J'));
        self::assertFalse($this->stringable('jason')->startsWith(''));
        self::assertFalse($this->stringable('7')->startsWith(' 7'));
        self::assertTrue($this->stringable('7a')->startsWith('7'));
        self::assertTrue($this->stringable('7a')->startsWith('7'));
        self::assertTrue($this->stringable('7.12a')->startsWith('7.12'));
        self::assertFalse($this->stringable('7.12a')->startsWith('7.13'));
        self::assertTrue($this->stringable('7.123')->startsWith('7'));
        self::assertTrue($this->stringable('7.123')->startsWith('7.12'));
        self::assertFalse($this->stringable('7.123')->startsWith('7.13'));
        // Test for multibyte string support
        self::assertTrue($this->stringable('Jönköping')->startsWith('Jö'));
        self::assertTrue($this->stringable('Malmö')->startsWith('Malmö'));
        self::assertFalse(
            $this->stringable('Jönköping')->startsWith('Jonko'),
        );
        self::assertFalse($this->stringable('Malmö')->startsWith('Malmo'));
    }

    public function testDoesntStartWith(): void {
        self::assertFalse($this->stringable('jason')->doesntStartWith('jas'));
        self::assertFalse($this->stringable('jason')->doesntStartWith('jason'));
        self::assertFalse(
            $this->stringable('jason')->doesntStartWith(vec['jas']),
        );
        self::assertFalse(
            $this->stringable('jason')->doesntStartWith(vec['day', 'jas']),
        );
        self::assertFalse(
            $this->stringable('jason')
                ->doesntStartWith(new Collection(vec['day', 'jas'])),
        );
        self::assertTrue($this->stringable('jason')->doesntStartWith('day'));
        self::assertTrue(
            $this->stringable('jason')->doesntStartWith(vec['day']),
        );
        self::assertTrue($this->stringable('jason')->doesntStartWith(''));
        self::assertTrue($this->stringable('jason')->doesntStartWith(vec['']));
        self::assertTrue($this->stringable('0123')->doesntStartWith(vec['']));
        self::assertFalse($this->stringable('0123')->doesntStartWith('0'));
        self::assertTrue($this->stringable('jason')->doesntStartWith('J'));
        self::assertTrue($this->stringable('jason')->doesntStartWith(''));
        self::assertTrue($this->stringable('7')->doesntStartWith(' 7'));
        self::assertFalse($this->stringable('7a')->doesntStartWith('7'));
        self::assertFalse($this->stringable('7a')->doesntStartWith('7'));
        self::assertFalse($this->stringable('7.12a')->doesntStartWith('7.12'));
        self::assertTrue($this->stringable('7.12a')->doesntStartWith('7.13'));
        self::assertFalse($this->stringable('7.123')->doesntStartWith('7'));
        self::assertFalse($this->stringable('7.123')->doesntStartWith('7.12'));
        self::assertTrue($this->stringable('7.123')->doesntStartWith('7.13'));
        // Test for multibyte string support
        self::assertFalse(
            $this->stringable('Jönköping')->doesntStartWith('Jö'),
        );
        self::assertFalse(
            $this->stringable('Malmö')->doesntStartWith('Malmö'),
        );
        self::assertTrue(
            $this->stringable('Jönköping')->doesntStartWith('Jonko'),
        );
        self::assertTrue($this->stringable('Malmö')->doesntStartWith('Malmo'));
    }

    public function testEndsWith(): void {
        self::assertTrue($this->stringable('jason')->endsWith('on'));
        self::assertTrue($this->stringable('jason')->endsWith('jason'));
        self::assertTrue($this->stringable('jason')->endsWith(vec['on']));
        self::assertTrue($this->stringable('jason')->endsWith(vec['no', 'on']));
        self::assertTrue(
            $this->stringable('jason')
                ->endsWith(new Collection(vec['no', 'on'])),
        );
        self::assertFalse($this->stringable('jason')->endsWith('no'));
        self::assertFalse($this->stringable('jason')->endsWith(vec['no']));
        self::assertFalse($this->stringable('jason')->endsWith(''));
        self::assertFalse($this->stringable('jason')->endsWith(vec['']));
        self::assertFalse($this->stringable('jason')->endsWith('N'));
        self::assertFalse($this->stringable('7')->endsWith(' 7'));
        self::assertTrue($this->stringable('a7')->endsWith('7'));
        self::assertTrue($this->stringable('a7.12')->endsWith('7.12'));
        self::assertFalse($this->stringable('a7.12')->endsWith('7.13'));
        self::assertTrue($this->stringable('0.27')->endsWith('7'));
        self::assertTrue($this->stringable('0.27')->endsWith('0.27'));
        self::assertFalse($this->stringable('0.27')->endsWith('8'));
        // Test for multibyte string support
        self::assertTrue($this->stringable('Jönköping')->endsWith('öping'));
        self::assertTrue($this->stringable('Malmö')->endsWith('mö'));
        self::assertFalse($this->stringable('Jönköping')->endsWith('oping'));
        self::assertFalse($this->stringable('Malmö')->endsWith('mo'));
    }

    public function testDoesntEndWith(): void {
        self::assertFalse($this->stringable('jason')->doesntEndWith('on'));
        self::assertFalse($this->stringable('jason')->doesntEndWith('jason'));
        self::assertFalse($this->stringable('jason')->doesntEndWith(vec['on']));
        self::assertFalse(
            $this->stringable('jason')->doesntEndWith(vec['no', 'on']),
        );
        self::assertFalse(
            $this->stringable('jason')
                ->doesntEndWith(new Collection(vec['no', 'on'])),
        );
        self::assertTrue($this->stringable('jason')->doesntEndWith('no'));
        self::assertTrue($this->stringable('jason')->doesntEndWith(vec['no']));
        self::assertTrue($this->stringable('jason')->doesntEndWith(''));
        self::assertTrue($this->stringable('jason')->doesntEndWith(vec['']));
        self::assertTrue($this->stringable('jason')->doesntEndWith('N'));
        self::assertTrue($this->stringable('7')->doesntEndWith(' 7'));
        self::assertFalse($this->stringable('a7')->doesntEndWith('7'));
        self::assertFalse($this->stringable('a7.12')->doesntEndWith('7.12'));
        self::assertTrue($this->stringable('a7.12')->doesntEndWith('7.13'));
        self::assertFalse($this->stringable('0.27')->doesntEndWith('7'));
        self::assertFalse($this->stringable('0.27')->doesntEndWith('0.27'));
        self::assertTrue($this->stringable('0.27')->doesntEndWith('8'));
        // Test for multibyte string support
        self::assertFalse(
            $this->stringable('Jönköping')->doesntEndWith('öping'),
        );
        self::assertFalse($this->stringable('Malmö')->doesntEndWith('mö'));
        self::assertTrue(
            $this->stringable('Jönköping')->doesntEndWith('oping'),
        );
        self::assertTrue($this->stringable('Malmö')->doesntEndWith('mo'));
    }

    public function testExcerpt(): void {
        self::assertSame(
            '...is a beautiful morn...',
            $this->stringable('This is a beautiful morning')
                ->excerpt('beautiful', shape('radius' => 5)),
        );
    }

    public function testBefore(): void {
        self::assertSame(
            'han',
            $this->stringable('hannah')->before('nah')->toString(),
        );
        self::assertSame(
            'ha',
            $this->stringable('hannah')->before('n')->toString(),
        );
        self::assertSame(
            'ééé ',
            $this->stringable('ééé hannah')->before('han')->toString(),
        );
        self::assertSame(
            'hannah',
            $this->stringable('hannah')->before('xxxx')->toString(),
        );
        self::assertSame(
            'hannah',
            $this->stringable('hannah')->before('')->toString(),
        );
        self::assertSame(
            'han',
            $this->stringable('han0nah')->before('0')->toString(),
        );
        self::assertSame(
            'han',
            $this->stringable('han2nah')->before('2')->toString(),
        );
    }

    public function testBeforeLast(): void {
        self::assertSame(
            'yve',
            $this->stringable('yvette')->beforeLast('tte')->toString(),
        );
        self::assertSame(
            'yvet',
            $this->stringable('yvette')->beforeLast('t')->toString(),
        );
        self::assertSame(
            'ééé ',
            $this->stringable('ééé yvette')->beforeLast('yve')->toString(),
        );
        self::assertSame(
            '',
            $this->stringable('yvette')->beforeLast('yve')->toString(),
        );
        self::assertSame(
            'yvette',
            $this->stringable('yvette')->beforeLast('xxxx')->toString(),
        );
        self::assertSame(
            'yvette',
            $this->stringable('yvette')->beforeLast('')->toString(),
        );
        self::assertSame(
            'yv0et',
            $this->stringable('yv0et0te')->beforeLast('0')->toString(),
        );
        self::assertSame(
            'yv2et',
            $this->stringable('yv2et2te')->beforeLast('2')->toString(),
        );
    }

    public function testBetween(): void {
        self::assertSame(
            'abc',
            $this->stringable('abc')->between('', 'c')->toString(),
        );
        self::assertSame(
            'abc',
            $this->stringable('abc')->between('a', '')->toString(),
        );
        self::assertSame(
            'abc',
            $this->stringable('abc')->between('', '')->toString(),
        );
        self::assertSame(
            'b',
            $this->stringable('abc')->between('a', 'c')->toString(),
        );
        self::assertSame(
            'b',
            $this->stringable('dddabc')->between('a', 'c')->toString(),
        );
        self::assertSame(
            'b',
            $this->stringable('abcddd')->between('a', 'c')->toString(),
        );
        self::assertSame(
            'b',
            $this->stringable('dddabcddd')->between('a', 'c')->toString(),
        );
        self::assertSame(
            'nn',
            $this->stringable('hannah')->between('ha', 'ah')->toString(),
        );
        self::assertSame(
            'a]ab[b',
            $this->stringable('[a]ab[b]')->between('[', ']')->toString(),
        );
        self::assertSame(
            'foo',
            $this->stringable('foofoobar')->between('foo', 'bar')->toString(),
        );
        self::assertSame(
            'bar',
            $this->stringable('foobarbar')->between('foo', 'bar')->toString(),
        );
    }

    public function testBetweenFirst(): void {
        self::assertSame(
            'abc',
            $this->stringable('abc')->betweenFirst('', 'c')->toString(),
        );
        self::assertSame(
            'abc',
            $this->stringable('abc')->betweenFirst('a', '')->toString(),
        );
        self::assertSame(
            'abc',
            $this->stringable('abc')->betweenFirst('', '')->toString(),
        );
        self::assertSame(
            'b',
            $this->stringable('abc')->betweenFirst('a', 'c')->toString(),
        );
        self::assertSame(
            'b',
            $this->stringable('dddabc')->betweenFirst('a', 'c')->toString(),
        );
        self::assertSame(
            'b',
            $this->stringable('abcddd')->betweenFirst('a', 'c')->toString(),
        );
        self::assertSame(
            'b',
            $this->stringable('dddabcddd')->betweenFirst('a', 'c')->toString(),
        );
        self::assertSame(
            'nn',
            $this->stringable('hannah')->betweenFirst('ha', 'ah')->toString(),
        );
        self::assertSame(
            'a',
            $this->stringable('[a]ab[b]')->betweenFirst('[', ']')->toString(),
        );
        self::assertSame(
            'foo',
            $this->stringable('foofoobar')
                ->betweenFirst('foo', 'bar')
                ->toString(),
        );
        self::assertSame(
            '',
            $this->stringable('foobarbar')
                ->betweenFirst('foo', 'bar')
                ->toString(),
        );
    }

    public function testAfter(): void {
        self::assertSame(
            'nah',
            $this->stringable('hannah')->after('han')->toString(),
        );
        self::assertSame(
            'nah',
            $this->stringable('hannah')->after('n')->toString(),
        );
        self::assertSame(
            'nah',
            $this->stringable('ééé hannah')->after('han')->toString(),
        );
        self::assertSame(
            'hannah',
            $this->stringable('hannah')->after('xxxx')->toString(),
        );
        self::assertSame(
            'hannah',
            $this->stringable('hannah')->after('')->toString(),
        );
        self::assertSame(
            'nah',
            $this->stringable('han0nah')->after('0')->toString(),
        );
        self::assertSame(
            'nah',
            $this->stringable('han2nah')->after('2')->toString(),
        );
    }

    public function testAfterLast(): void {
        self::assertSame(
            'tte',
            $this->stringable('yvette')->afterLast('yve')->toString(),
        );
        self::assertSame(
            'e',
            $this->stringable('yvette')->afterLast('t')->toString(),
        );
        self::assertSame(
            'e',
            $this->stringable('ééé yvette')->afterLast('t')->toString(),
        );
        self::assertSame(
            '',
            $this->stringable('yvette')->afterLast('tte')->toString(),
        );
        self::assertSame(
            'yvette',
            $this->stringable('yvette')->afterLast('xxxx')->toString(),
        );
        self::assertSame(
            'yvette',
            $this->stringable('yvette')->afterLast('')->toString(),
        );
        self::assertSame(
            'te',
            $this->stringable('yv0et0te')->afterLast('0')->toString(),
        );
        self::assertSame(
            'te',
            $this->stringable('yv2et2te')->afterLast('2')->toString(),
        );
        self::assertSame(
            'foo',
            $this->stringable('----foo')->afterLast('---')->toString(),
        );
    }

    public function testContains(): void {
        self::assertTrue($this->stringable('taylor')->contains('ylo'));
        self::assertTrue($this->stringable('taylor')->contains('taylor'));
        self::assertTrue($this->stringable('taylor')->contains(vec['ylo']));
        self::assertTrue(
            $this->stringable('taylor')->contains(vec['xxx', 'ylo']),
        );
        self::assertTrue(
            $this->stringable('taylor')
                ->contains(new Collection(vec['xxx', 'ylo'])),
        );
        self::assertTrue(
            $this->stringable('taylor')->contains(vec['LOR'], true),
        );
        self::assertFalse($this->stringable('taylor')->contains('xxx'));
        self::assertFalse($this->stringable('taylor')->contains(vec['xxx']));
        self::assertFalse($this->stringable('taylor')->contains(''));
    }

    public function testContainsAll(): void {
        self::assertTrue(
            $this->stringable('taylor otwell')
                ->containsAll(vec['taylor', 'otwell']),
        );
        self::assertTrue(
            $this->stringable('taylor otwell')
                ->containsAll(vec['TAYLOR', 'OTWELL'], true),
        );
        self::assertTrue(
            $this->stringable('taylor otwell')
                ->containsAll(new Collection(vec['taylor', 'otwell'])),
        );
        self::assertTrue(
            $this->stringable('taylor otwell')->containsAll(vec['taylor']),
        );
        self::assertFalse(
            $this->stringable('taylor otwell')
                ->containsAll(vec['taylor', 'xxx']),
        );
    }

    public function testDoesntContain(): void {
        self::assertTrue($this->stringable('taylor')->doesntContain('xxx'));
        self::assertTrue(
            $this->stringable('taylor')->doesntContain(vec['xxx']),
        );
        self::assertTrue(
            $this->stringable('taylor')->doesntContain(vec['xxx', 'yyy']),
        );
        self::assertTrue(
            $this->stringable('taylor')
                ->doesntContain(new Collection(vec['xxx', 'yyy'])),
        );
        self::assertTrue($this->stringable('taylor')->doesntContain(''));
        self::assertFalse($this->stringable('taylor')->doesntContain('ylo'));
        self::assertFalse($this->stringable('taylor')->doesntContain('taylor'));
        self::assertFalse(
            $this->stringable('taylor')->doesntContain(vec['xxx', 'ylo']),
        );
        self::assertFalse(
            $this->stringable('taylor')->doesntContain(vec['LOR'], true),
        );
    }

    public function testParseCallback(): void {
        self::assertSame(
            tuple('Class', 'method'),
            $this->stringable('Class@method')->parseCallback('foo'),
        );
        self::assertSame(
            tuple('Class', 'foo'),
            $this->stringable('Class')->parseCallback('foo'),
        );
        self::assertSame(
            tuple('Class', null),
            $this->stringable('Class')->parseCallback(),
        );
    }

    public function testSlug(): void {
        self::assertSame(
            'hello-world',
            $this->stringable('hello world')->slug()->toString(),
        );
        self::assertSame(
            'hello-world',
            $this->stringable('hello-world')->slug()->toString(),
        );
        self::assertSame(
            'hello-world',
            $this->stringable('hello_world')->slug()->toString(),
        );
        self::assertSame(
            'hello_world',
            $this->stringable('hello_world')->slug('_')->toString(),
        );
        self::assertSame(
            'user-at-host',
            $this->stringable('user@host')->slug()->toString(),
        );
        self::assertSame(
            'سلام-دنیا',
            $this->stringable('سلام دنیا')->slug('-', null)->toString(),
        );
        self::assertSame(
            'sometext',
            $this->stringable('some text')->slug('')->toString(),
        );
        self::assertSame('', $this->stringable('')->slug('')->toString());
        self::assertSame('', $this->stringable('')->slug()->toString());
    }

    public function testSquish(): void {
        self::assertSame(
            'words with spaces',
            $this->stringable(' words  with   spaces ')->squish()->toString(),
        );
        self::assertSame(
            'words with spaces',
            $this->stringable("words\t\twith\n\nspaces")->squish()->toString(),
        );
        self::assertSame(
            'words with spaces',
            $this->stringable(
                "\n            words\n            with\n            spaces\n        ",
            )
                ->squish()
                ->toString(),
        );
        self::assertSame(
            'laravel php framework',
            $this->stringable('   laravel   php   framework   ')
                ->squish()
                ->toString(),
        );
        self::assertSame(
            '123',
            $this->stringable('   123    ')->squish()->toString(),
        );
        self::assertSame('だ', $this->stringable('だ')->squish()->toString());
        self::assertSame('ム', $this->stringable('ム')->squish()->toString());
        self::assertSame(
            'だ',
            $this->stringable('   だ    ')->squish()->toString(),
        );
        self::assertSame(
            'ム',
            $this->stringable('   ム    ')->squish()->toString(),
        );
        self::assertSame(
            'ム',
            $this->stringable(
                "\u{FEFF}\u{00A0}  ム \u{FEFF}\u{FEFF} \u{00A0}\u{00A0}\u{FEFF}",
            )
                ->squish()
                ->toString(),
        );
    }

    public function testStart(): void {
        self::assertSame(
            '/test/string',
            $this->stringable('test/string')->start('/')->toString(),
        );
        self::assertSame(
            '/test/string',
            $this->stringable('/test/string')->start('/')->toString(),
        );
        self::assertSame(
            '/test/string',
            $this->stringable('//test/string')->start('/')->toString(),
        );
    }

    public function testFinish(): void {
        self::assertSame(
            'abbc',
            $this->stringable('ab')->finish('bc')->toString(),
        );
        self::assertSame(
            'abbc',
            $this->stringable('abbcbc')->finish('bc')->toString(),
        );
        self::assertSame(
            'abcbbc',
            $this->stringable('abcbbcbc')->finish('bc')->toString(),
        );
    }

    public function testIs(): void {
        self::assertTrue($this->stringable('/')->is('/'));
        self::assertFalse($this->stringable('/')->is(' /'));
        self::assertFalse($this->stringable('/a')->is('/'));
        self::assertTrue($this->stringable('foo/bar/baz')->is('foo/*'));

        self::assertTrue($this->stringable('App\Class@method')->is('*@*'));
        self::assertTrue($this->stringable('app\Class@')->is('*@*'));
        self::assertTrue($this->stringable('@method')->is('*@*'));

        // is case sensitive
        self::assertFalse($this->stringable('foo/bar/baz')->is('*BAZ*'));
        self::assertFalse($this->stringable('foo/bar/baz')->is('*FOO*'));
        self::assertFalse($this->stringable('a')->is('A'));

        // is not case sensitive
        self::assertTrue($this->stringable('a')->is('A', true));
        self::assertTrue($this->stringable('foo/bar/baz')->is('*BAZ*', true));
        self::assertTrue($this->stringable('a/')->is(vec['A*', 'B*'], true));
        self::assertFalse($this->stringable('f/')->is(vec['A*', 'B*'], true));
        self::assertTrue($this->stringable('foo')->is('FOO', true));
        self::assertTrue($this->stringable('foo/bar/baz')->is('*FOO*', true));
        self::assertTrue($this->stringable('FOO/bar')->is('foo/*', true));

        // Accepts array of patterns
        self::assertTrue($this->stringable('a/')->is(vec['a*', 'b*']));
        self::assertTrue($this->stringable('b/')->is(vec['a*', 'b*']));
        self::assertFalse($this->stringable('f/')->is(vec['a*', 'b*']));

        // numeric values and patterns
        self::assertFalse($this->stringable('123')->is(vec['a*', 'b*']));
        self::assertTrue($this->stringable('11211')->is(vec['*2*', 'b*']));

        self::assertTrue($this->stringable('blah/baz/foo')->is('*/foo'));

        self::assertTrue($this->stringable('foo/bar/baz')->is('foo/bar/baz'));
        self::assertTrue($this->stringable('foo/bar/baz')->is('foo/*'));

        // empty patterns
        self::assertFalse($this->stringable('test')->is(vec[]));
    }

    public function testIsWithMultilineStrings(): void {
        self::assertFalse($this->stringable("/\n")->is('/'));
        self::assertTrue($this->stringable("/\n")->is('/*'));
        self::assertTrue($this->stringable("/\n")->is('*/*'));
        self::assertTrue($this->stringable("\n/\n")->is('*/*'));

        self::assertTrue($this->stringable("\n")->is('*'));
        self::assertTrue($this->stringable("\n\n")->is('*'));
        self::assertFalse($this->stringable("\n")->is(''));
        self::assertFalse($this->stringable("\n\n")->is(''));

        $multilineValue = "<?php\n\nnamespace Illuminate\\Tests\\Support;\n\n".
            'use Exception;';

        $s = $this->stringable($multilineValue);
        self::assertTrue($s->is($multilineValue));
        self::assertTrue($s->is('*'));
        self::assertTrue($s->is('*namespace Illuminate\Tests\*'));
        self::assertFalse($s->is('namespace Illuminate\Tests\*'));
        self::assertFalse($s->is('*namespace Illuminate\Tests'));
        self::assertTrue($s->is('<?php*'));
        self::assertTrue($s->is('<?php*namespace Illuminate\Tests\*'));
        self::assertFalse($s->is('use Exception;'));
        self::assertFalse($s->is('use Exception;*'));
        self::assertTrue($s->is('*use Exception;'));
    }

    public function testKebab(): void {
        self::assertSame(
            'laravel-php-framework',
            $this->stringable('LaravelPhpFramework')->kebab()->toString(),
        );
    }

    public function testChopStart(): void {
        self::assertSame(
            'laravel.com',
            $this->stringable('http://laravel.com')
                ->chopStart('http://')
                ->toString(),
        );
        self::assertSame(
            'http://laravel.com',
            $this->stringable('http://laravel.com')
                ->chopStart('https://')
                ->toString(),
        );
        self::assertSame(
            'laravel.com',
            $this->stringable('http://laravel.com')
                ->chopStart(vec['https://', 'http://'])
                ->toString(),
        );
    }

    public function testChopEnd(): void {
        self::assertSame(
            'path/to/file',
            $this->stringable('path/to/file.php')->chopEnd('.php')->toString(),
        );
        self::assertSame(
            'path/to/file.php',
            $this->stringable('path/to/file.php')->chopEnd('.html')->toString(),
        );
        self::assertSame(
            'path/to/file',
            $this->stringable('path/to/file.php')
                ->chopEnd(vec['.html', '.php'])
                ->toString(),
        );
    }

    public function testLower(): void {
        self::assertSame(
            'foo bar baz',
            $this->stringable('FOO BAR BAZ')->lower()->toString(),
        );
        self::assertSame(
            'foo bar baz',
            $this->stringable('fOo Bar bAz')->lower()->toString(),
        );
    }

    public function testUpper(): void {
        self::assertSame(
            'FOO BAR BAZ',
            $this->stringable('foo bar baz')->upper()->toString(),
        );
        self::assertSame(
            'FOO BAR BAZ',
            $this->stringable('foO bAr BaZ')->upper()->toString(),
        );
    }

    public function testLimit(): void {
        self::assertSame(
            'Laravel is...',
            $this->stringable(
                'Laravel is a free, open source PHP web application framework.',
            )
                ->limit(10)
                ->toString(),
        );
        self::assertSame(
            '这是一...',
            $this->stringable('这是一段中文')->limit(6)->toString(),
        );

        $string = 'The PHP framework for web artisans.';
        self::assertSame(
            'The PHP...',
            $this->stringable($string)->limit(7)->toString(),
        );
        self::assertSame(
            'The PHP',
            $this->stringable($string)->limit(7, '')->toString(),
        );
        self::assertSame(
            'The PHP framework for web artisans.',
            $this->stringable($string)->limit(100)->toString(),
        );

        $nonAsciiString = '这是一段中文';
        self::assertSame(
            '这是一...',
            $this->stringable($nonAsciiString)->limit(6)->toString(),
        );
        self::assertSame(
            '这是一',
            $this->stringable($nonAsciiString)->limit(6, '')->toString(),
        );
    }

    public function testLength(): void {
        self::assertSame(11, $this->stringable('foo bar baz')->length());
        self::assertSame(11, $this->stringable('foo bar baz')->length('UTF-8'));
    }

    public function testReplace(): void {
        self::assertSame(
            'foo/foo/foo',
            $this->stringable('?/?/?')->replace('?', 'foo')->toString(),
        );
        self::assertSame(
            'foo/foo/foo',
            $this->stringable('x/x/x')->replace('X', 'foo', false)->toString(),
        );
        self::assertSame(
            'bar/bar',
            $this->stringable('?/?')->replace('?', 'bar')->toString(),
        );
        self::assertSame(
            '?/?/?',
            $this->stringable('? ? ?')->replace(' ', '/')->toString(),
        );
        self::assertSame(
            'foo/bar/baz/bam',
            $this->stringable('?1/?2/?3/?4')
                ->replace(
                    vec['?1', '?2', '?3', '?4'],
                    vec['foo', 'bar', 'baz', 'bam'],
                )
                ->toString(),
        );
        self::assertSame(
            '?1/?2/?3/?4',
            $this->stringable('foo/bar/baz/bam')
                ->replace(
                    vec['Foo', 'BaR', 'BAZ', 'bAm'],
                    vec['?1', '?2', '?3', '?4'],
                    false,
                )
                ->toString(),
        );
        self::assertSame(
            'foo/bar/baz/bam',
            $this->stringable('?1/?2/?3/?4')
                ->replace(
                    new Collection(vec['?1', '?2', '?3', '?4']),
                    new Collection(vec['foo', 'bar', 'baz', 'bam']),
                )
                ->toString(),
        );
    }

    public function testReplaceArray(): void {
        self::assertSame(
            'foo/bar/baz',
            $this->stringable('?/?/?')
                ->replaceArray('?', vec['foo', 'bar', 'baz'])
                ->toString(),
        );
        self::assertSame(
            'foo/bar/baz/?',
            $this->stringable('?/?/?/?')
                ->replaceArray('?', vec['foo', 'bar', 'baz'])
                ->toString(),
        );
        self::assertSame(
            'foo/bar',
            $this->stringable('?/?')
                ->replaceArray('?', vec['foo', 'bar', 'baz'])
                ->toString(),
        );
        self::assertSame(
            '?/?/?',
            $this->stringable('?/?/?')
                ->replaceArray('x', vec['foo', 'bar', 'baz'])
                ->toString(),
        );
        self::assertSame(
            'foo?/bar/baz',
            $this->stringable('?/?/?')
                ->replaceArray('?', vec['foo?', 'bar', 'baz'])
                ->toString(),
        );
        self::assertSame(
            'foo/bar',
            $this->stringable('?/?')
                ->replaceArray('?', dict[1 => 'foo', 2 => 'bar'])
                ->toString(),
        );
        self::assertSame(
            'foo/bar',
            $this->stringable('?/?')
                ->replaceArray('?', dict['x' => 'foo', 'y' => 'bar'])
                ->toString(),
        );
        self::assertSame(
            'foo/bar',
            $this->stringable('?/?')
                ->replaceArray(
                    '?',
                    new Collection(dict['x' => 'foo', 'y' => 'bar']),
                )
                ->toString(),
        );
    }

    public function testReplaceFirst(): void {
        self::assertSame(
            'fooqux foobar',
            $this->stringable('foobar foobar')
                ->replaceFirst('bar', 'qux')
                ->toString(),
        );
        self::assertSame(
            'foo/qux? foo/bar?',
            $this->stringable('foo/bar? foo/bar?')
                ->replaceFirst('bar?', 'qux?')
                ->toString(),
        );
        self::assertSame(
            'foo foobar',
            $this->stringable('foobar foobar')
                ->replaceFirst('bar', '')
                ->toString(),
        );
        self::assertSame(
            'foobar foobar',
            $this->stringable('foobar foobar')
                ->replaceFirst('xxx', 'yyy')
                ->toString(),
        );
        self::assertSame(
            'foobar foobar',
            $this->stringable('foobar foobar')
                ->replaceFirst('', 'yyy')
                ->toString(),
        );
        // Test for multibyte string support
        self::assertSame(
            'Jxxxnköping Malmö',
            $this->stringable('Jönköping Malmö')
                ->replaceFirst('ö', 'xxx')
                ->toString(),
        );
        self::assertSame(
            'Jönköping Malmö',
            $this->stringable('Jönköping Malmö')
                ->replaceFirst('', 'yyy')
                ->toString(),
        );
    }

    public function testReplaceStart(): void {
        self::assertSame(
            'foobar foobar',
            $this->stringable('foobar foobar')
                ->replaceStart('bar', 'qux')
                ->toString(),
        );
        self::assertSame(
            'foo/bar? foo/bar?',
            $this->stringable('foo/bar? foo/bar?')
                ->replaceStart('bar?', 'qux?')
                ->toString(),
        );
        self::assertSame(
            'quxbar foobar',
            $this->stringable('foobar foobar')
                ->replaceStart('foo', 'qux')
                ->toString(),
        );
        self::assertSame(
            'qux? foo/bar?',
            $this->stringable('foo/bar? foo/bar?')
                ->replaceStart('foo/bar?', 'qux?')
                ->toString(),
        );
        self::assertSame(
            'bar foobar',
            $this->stringable('foobar foobar')
                ->replaceStart('foo', '')
                ->toString(),
        );
        self::assertSame(
            '1',
            $this->stringable('0')->replaceStart('0', '1')->toString(),
        );
        // Test for multibyte string support
        self::assertSame(
            'xxxnköping Malmö',
            $this->stringable('Jönköping Malmö')
                ->replaceStart('Jö', 'xxx')
                ->toString(),
        );
        self::assertSame(
            'Jönköping Malmö',
            $this->stringable('Jönköping Malmö')
                ->replaceStart('', 'yyy')
                ->toString(),
        );
    }

    public function testReplaceLast(): void {
        self::assertSame(
            'foobar fooqux',
            $this->stringable('foobar foobar')
                ->replaceLast('bar', 'qux')
                ->toString(),
        );
        self::assertSame(
            'foo/bar? foo/qux?',
            $this->stringable('foo/bar? foo/bar?')
                ->replaceLast('bar?', 'qux?')
                ->toString(),
        );
        self::assertSame(
            'foobar foo',
            $this->stringable('foobar foobar')
                ->replaceLast('bar', '')
                ->toString(),
        );
        self::assertSame(
            'foobar foobar',
            $this->stringable('foobar foobar')
                ->replaceLast('xxx', 'yyy')
                ->toString(),
        );
        self::assertSame(
            'foobar foobar',
            $this->stringable('foobar foobar')
                ->replaceLast('', 'yyy')
                ->toString(),
        );
        // Test for multibyte string support
        self::assertSame(
            'Malmö Jönkxxxping',
            $this->stringable('Malmö Jönköping')
                ->replaceLast('ö', 'xxx')
                ->toString(),
        );
        self::assertSame(
            'Malmö Jönköping',
            $this->stringable('Malmö Jönköping')
                ->replaceLast('', 'yyy')
                ->toString(),
        );
    }

    public function testReplaceEnd(): void {
        self::assertSame(
            'foobar fooqux',
            $this->stringable('foobar foobar')
                ->replaceEnd('bar', 'qux')
                ->toString(),
        );
        self::assertSame(
            'foo/bar? foo/qux?',
            $this->stringable('foo/bar? foo/bar?')
                ->replaceEnd('bar?', 'qux?')
                ->toString(),
        );
        self::assertSame(
            'foobar foo',
            $this->stringable('foobar foobar')
                ->replaceEnd('bar', '')
                ->toString(),
        );
        self::assertSame(
            'foobar foobar',
            $this->stringable('foobar foobar')
                ->replaceLast('xxx', 'yyy')
                ->toString(),
        );
        self::assertSame(
            'foobar foobar',
            $this->stringable('foobar foobar')
                ->replaceEnd('', 'yyy')
                ->toString(),
        );
        self::assertSame(
            'fooxxx foobar',
            $this->stringable('fooxxx foobar')
                ->replaceEnd('xxx', 'yyy')
                ->toString(),
        );

        // Test for multibyte string support
        self::assertSame(
            'Malmö Jönköping',
            $this->stringable('Malmö Jönköping')
                ->replaceEnd('ö', 'xxx')
                ->toString(),
        );
        self::assertSame(
            'Malmö Jönkyyy',
            $this->stringable('Malmö Jönköping')
                ->replaceEnd('öping', 'yyy')
                ->toString(),
        );
    }

    public function testRemove(): void {
        self::assertSame(
            'Fbar',
            $this->stringable('Foobar')->remove('o')->toString(),
        );
        self::assertSame(
            'Foo',
            $this->stringable('Foobar')->remove('bar')->toString(),
        );
        self::assertSame(
            'oobar',
            $this->stringable('Foobar')->remove('F')->toString(),
        );
        self::assertSame(
            'Foobar',
            $this->stringable('Foobar')->remove('f')->toString(),
        );
        self::assertSame(
            'oobar',
            $this->stringable('Foobar')->remove('f', false)->toString(),
        );

        self::assertSame(
            'Fbr',
            $this->stringable('Foobar')->remove(vec['o', 'a'])->toString(),
        );
        self::assertSame(
            'Fbr',
            $this->stringable('Foobar')
                ->remove(new Collection(vec['o', 'a']))
                ->toString(),
        );
        self::assertSame(
            'Fooar',
            $this->stringable('Foobar')->remove(vec['f', 'b'])->toString(),
        );
        self::assertSame(
            'ooar',
            $this->stringable('Foobar')
                ->remove(vec['f', 'b'], false)
                ->toString(),
        );
        self::assertSame(
            'Foobar',
            $this->stringable('Foo|bar')->remove(vec['f', '|'])->toString(),
        );
    }

    public function testReverse(): void {
        self::assertSame(
            'FooBar',
            $this->stringable('raBooF')->reverse()->toString(),
        );
        self::assertSame(
            'Teniszütő',
            $this->stringable('őtüzsineT')->reverse()->toString(),
        );
        self::assertSame(
            '❤MultiByte☆',
            $this->stringable('☆etyBitluM❤')->reverse()->toString(),
        );
    }

    public function testSnake(): void {
        self::assertSame(
            'laravel_p_h_p_framework',
            $this->stringable('LaravelPHPFramework')->snake()->toString(),
        );
        self::assertSame(
            'laravel_php_framework',
            $this->stringable('LaravelPhpFramework')->snake()->toString(),
        );
        self::assertSame(
            'laravel php framework',
            $this->stringable('LaravelPhpFramework')->snake(' ')->toString(),
        );
        self::assertSame(
            'laravel_php_framework',
            $this->stringable('Laravel Php Framework')->snake()->toString(),
        );
        self::assertSame(
            'laravel_php_framework',
            $this->stringable('Laravel    Php      Framework   ')
                ->snake()
                ->toString(),
        );
        // ensure cache keys don't overlap
        self::assertSame(
            'laravel__php__framework',
            $this->stringable('LaravelPhpFramework')->snake('__')->toString(),
        );
        self::assertSame(
            'laravel_php_framework_',
            $this->stringable('LaravelPhpFramework_')->snake('_')->toString(),
        );
        self::assertSame(
            'laravel_php_framework',
            $this->stringable('laravel php Framework')->snake()->toString(),
        );
        self::assertSame(
            'laravel_php_frame_work',
            $this->stringable('laravel php FrameWork')->snake()->toString(),
        );
        // prevent breaking changes
        self::assertSame(
            'foo-bar',
            $this->stringable('foo-bar')->snake()->toString(),
        );
        self::assertSame(
            'foo-_bar',
            $this->stringable('Foo-Bar')->snake()->toString(),
        );
        self::assertSame(
            'foo__bar',
            $this->stringable('Foo_Bar')->snake()->toString(),
        );
        self::assertSame(
            'żółtałódka',
            $this->stringable('ŻółtaŁódka')->snake()->toString(),
        );
    }

    public function testStudly(): void {
        self::assertSame(
            'LaravelPHPFramework',
            $this->stringable('laravel_p_h_p_framework')->studly()->toString(),
        );
        self::assertSame(
            'LaravelPhpFramework',
            $this->stringable('laravel_php_framework')->studly()->toString(),
        );
        self::assertSame(
            'LaravelPhPFramework',
            $this->stringable('laravel-phP-framework')->studly()->toString(),
        );
        self::assertSame(
            'LaravelPhpFramework',
            $this->stringable('laravel  -_-  php   -_-   framework   ')
                ->studly()
                ->toString(),
        );

        self::assertSame(
            'FooBar',
            $this->stringable('fooBar')->studly()->toString(),
        );
        self::assertSame(
            'FooBar',
            $this->stringable('foo_bar')->studly()->toString(),
        );
        self::assertSame(
            'FooBar',
            $this->stringable('foo_bar')->studly()->toString(),
        ); // test cache
        self::assertSame(
            'FooBarBaz',
            $this->stringable('foo-barBaz')->studly()->toString(),
        );
        self::assertSame(
            'FooBarBaz',
            $this->stringable('foo-bar_baz')->studly()->toString(),
        );
    }

    public function testPascal(): void {
        self::assertSame(
            'LaravelPHPFramework',
            $this->stringable('laravel_p_h_p_framework')->pascal()->toString(),
        );
        self::assertSame(
            'LaravelPhpFramework',
            $this->stringable('laravel_php_framework')->pascal()->toString(),
        );
        self::assertSame(
            'LaravelPhPFramework',
            $this->stringable('laravel-phP-framework')->pascal()->toString(),
        );
        self::assertSame(
            'LaravelPhpFramework',
            $this->stringable('laravel  -_-  php   -_-   framework   ')
                ->pascal()
                ->toString(),
        );

        self::assertSame(
            'FooBar',
            $this->stringable('fooBar')->pascal()->toString(),
        );
        self::assertSame(
            'FooBar',
            $this->stringable('foo_bar')->pascal()->toString(),
        );
        self::assertSame(
            'FooBar',
            $this->stringable('foo_bar')->pascal()->toString(),
        ); // test cache
        self::assertSame(
            'FooBarBaz',
            $this->stringable('foo-barBaz')->pascal()->toString(),
        );
        self::assertSame(
            'FooBarBaz',
            $this->stringable('foo-bar_baz')->pascal()->toString(),
        );
    }

    public function testCamel(): void {
        self::assertSame(
            'laravelPHPFramework',
            $this->stringable('Laravel_p_h_p_framework')->camel()->toString(),
        );
        self::assertSame(
            'laravelPhpFramework',
            $this->stringable('Laravel_php_framework')->camel()->toString(),
        );
        self::assertSame(
            'laravelPhPFramework',
            $this->stringable('Laravel-phP-framework')->camel()->toString(),
        );
        self::assertSame(
            'laravelPhpFramework',
            $this->stringable('Laravel  -_-  php   -_-   framework   ')
                ->camel()
                ->toString(),
        );

        self::assertSame(
            'fooBar',
            $this->stringable('FooBar')->camel()->toString(),
        );
        self::assertSame(
            'fooBar',
            $this->stringable('foo_bar')->camel()->toString(),
        );
        self::assertSame(
            'fooBar',
            $this->stringable('foo_bar')->camel()->toString(),
        ); // test cache
        self::assertSame(
            'fooBarBaz',
            $this->stringable('Foo-barBaz')->camel()->toString(),
        );
        self::assertSame(
            'fooBarBaz',
            $this->stringable('foo-bar_baz')->camel()->toString(),
        );
    }

    public function testCharAt(): void {
        self::assertSame(
            'р',
            $this->stringable('Привет, мир!')->charAt(1),
        );
        self::assertSame(
            'ち',
            $this->stringable('「こんにちは世界」')->charAt(4),
        );
        self::assertSame(
            'w',
            $this->stringable('Привет, world!')->charAt(8),
        );
        self::assertSame(
            '界',
            $this->stringable('「こんにちは世界」')->charAt(-2),
        );
        self::assertNull(
            $this->stringable('「こんにちは世界」')->charAt(-200),
        );
        self::assertNull(
            $this->stringable('Привет, мир!')->charAt(100),
        );
    }

    public function testSubstr(): void {
        self::assertSame(
            'Ё',
            $this->stringable('БГДЖИЛЁ')->substr(-1)->toString(),
        );
        self::assertSame(
            'ЛЁ',
            $this->stringable('БГДЖИЛЁ')->substr(-2)->toString(),
        );
        self::assertSame(
            'И',
            $this->stringable('БГДЖИЛЁ')->substr(-3, 1)->toString(),
        );
        self::assertSame(
            'ДЖИЛ',
            $this->stringable('БГДЖИЛЁ')->substr(2, -1)->toString(),
        );
        self::assertSame(
            '',
            $this->stringable('БГДЖИЛЁ')->substr(4, -4)->toString(),
        );
        self::assertSame(
            'ИЛ',
            $this->stringable('БГДЖИЛЁ')->substr(-3, -1)->toString(),
        );
        self::assertSame(
            'ГДЖИЛЁ',
            $this->stringable('БГДЖИЛЁ')->substr(1)->toString(),
        );
        self::assertSame(
            'ГДЖ',
            $this->stringable('БГДЖИЛЁ')->substr(1, 3)->toString(),
        );
        self::assertSame(
            'БГДЖ',
            $this->stringable('БГДЖИЛЁ')->substr(0, 4)->toString(),
        );
        self::assertSame(
            'Ё',
            $this->stringable('БГДЖИЛЁ')->substr(-1, 1)->toString(),
        );
        self::assertSame('', $this->stringable('Б')->substr(2)->toString());
    }

    public function testSwap(): void {
        self::assertSame(
            'PHP 8 is fantastic',
            $this->stringable('PHP is awesome')
                ->swap(dict[
                    'PHP' => 'PHP 8',
                    'awesome' => 'fantastic',
                ])
                ->toString(),
        );
    }

    public function testSubstrCount(): void {
        $s = $this->stringable('laravelPHPFramework');
        self::assertSame(3, $s->substrCount('a'));
        self::assertSame(0, $s->substrCount('z'));
        self::assertSame(1, $s->substrCount('l', 2));
        self::assertSame(0, $s->substrCount('z', 2));
        self::assertSame(1, $s->substrCount('k', -1));
        self::assertSame(1, $s->substrCount('k', -1));
        self::assertSame(1, $s->substrCount('a', 1, 2));
        self::assertSame(1, $s->substrCount('a', 1, 2));
        self::assertSame(3, $s->substrCount('a', 1, -2));
        self::assertSame(1, $s->substrCount('a', -10, -3));
    }

    public function testPosition(): void {
        self::assertSame(7, $this->stringable('Hello, World!')->position('W'));
        self::assertSame(
            10,
            $this->stringable('This is a test string.')->position('test'),
        );
        self::assertSame(
            23,
            $this->stringable('This is a test string, test again.')
                ->position('test', 15),
        );
        self::assertSame(
            0,
            $this->stringable('Hello, World!')->position('Hello'),
        );
        self::assertSame(
            7,
            $this->stringable('Hello, World!')->position('World!'),
        );
        self::assertSame(
            10,
            $this->stringable('This is a tEsT string.')
                ->position('tEsT', 0, 'UTF-8'),
        );
        self::assertSame(
            7,
            $this->stringable('Hello, World!')->position('W', -6),
        );
        self::assertSame(
            18,
            $this->stringable('Äpfel, Birnen und Kirschen')
                ->position('Kirschen', -10, 'UTF-8'),
        );
        self::assertSame(
            9,
            $this->stringable('@%€/=!"][$')->position('$', 0, 'UTF-8'),
        );
        self::assertNull(
            $this->stringable('Hello, World!')->position('w', 0, 'UTF-8'),
        );
        self::assertNull(
            $this->stringable('Hello, World!')->position('X', 0, 'UTF-8'),
        );
        self::assertNull($this->stringable('')->position('test'));
        self::assertNull($this->stringable('Hello, World!')->position('X'));
    }

    public function testSubstrReplace(): void {
        self::assertSame(
            '12:00',
            $this->stringable('1200')->substrReplace(':', 2, 0)->toString(),
        );
        self::assertSame(
            'The Laravel Framework',
            $this->stringable('The Framework')
                ->substrReplace('Laravel ', 4, 0)
                ->toString(),
        );
        self::assertSame(
            'Laravel – The PHP Framework for Web Artisans',
            $this->stringable('Laravel Framework')
                ->substrReplace('– The PHP Framework for Web Artisans', 8)
                ->toString(),
        );
    }

    public function testPadBoth(): void {
        self::assertSame(
            '__Alien___',
            $this->stringable('Alien')->padBoth(10, '_')->toString(),
        );
        self::assertSame(
            '  Alien   ',
            $this->stringable('Alien')->padBoth(10)->toString(),
        );
        self::assertSame(
            '  ❤MultiByte☆   ',
            $this->stringable('❤MultiByte☆')->padBoth(16)->toString(),
        );
    }

    public function testPadLeft(): void {
        self::assertSame(
            '-=-=-Alien',
            $this->stringable('Alien')->padLeft(10, '-=')->toString(),
        );
        self::assertSame(
            '     Alien',
            $this->stringable('Alien')->padLeft(10)->toString(),
        );
        self::assertSame(
            '     ❤MultiByte☆',
            $this->stringable('❤MultiByte☆')->padLeft(16)->toString(),
        );
    }

    public function testPadRight(): void {
        self::assertSame(
            'Alien-----',
            $this->stringable('Alien')->padRight(10, '-')->toString(),
        );
        self::assertSame(
            'Alien     ',
            $this->stringable('Alien')->padRight(10)->toString(),
        );
        self::assertSame(
            '❤MultiByte☆     ',
            $this->stringable('❤MultiByte☆')->padRight(16)->toString(),
        );
    }

    public function testExplode(): void {
        self::assertSame(
            '["Foo","Bar","Baz"]',
            $this->stringable('Foo Bar Baz')->explode(' ')->__toString(),
        );

        //  with limit
        self::assertSame(
            '["Foo","Bar Baz"]',
            $this->stringable('Foo Bar Baz')->explode(' ', 2)->__toString(),
        );
        self::assertSame(
            '["Foo","Bar"]',
            $this->stringable('Foo Bar Baz')->explode(' ', -1)->__toString(),
        );
    }

    public function testChunk(): void {
        $chunks = $this->stringable('foobarbaz')->split(3);

        self::assertSame(vec['foo', 'bar', 'baz'], vec($chunks->all()));
    }

    public function testJsonSerialize(): void {
        self::assertSame('"foo"', \json_encode($this->stringable('foo')));
        self::assertSame(
            '"laravel-php-framework"',
            \json_encode($this->stringable('LaravelPhpFramework')->kebab()),
        );
        self::assertSame(
            '["laravel-php-framework"]',
            \json_encode(
                vec[$this->stringable('LaravelPhpFramework')->kebab()],
            ),
        );
        self::assertSame(
            '{"title":"laravel-php-framework"}',
            \json_encode(dict[
                'title' => $this->stringable('LaravelPhpFramework')->kebab(),
            ]),
        );
    }

    public function testTap(): void {
        $stringable = $this->stringable('foobarbaz');

        $fromTheTap = new Ref('');

        $stringable = $stringable->tap((Stringable $string) ==> {
            $fromTheTap->value = $string->substr(0, 3)->toString();
        });

        self::assertSame('foo', $fromTheTap->value);
        self::assertSame('foobarbaz', $stringable->toString());
    }

    public function testPipe(): void {
        $callback = (Stringable $_stringable): mixed ==> 'bar';

        self::assertSame(
            'bar',
            $this->stringable('foo')->pipe($callback)->toString(),
        );
    }

    public function testMask(): void {
        $s = $this->stringable('taylor@email.com');
        self::assertSame('tay*************', $s->mask('*', 3)->toString());
        self::assertSame('******@email.com', $s->mask('*', 0, 6)->toString());
        self::assertSame('tay*************', $s->mask('*', -13)->toString());
        self::assertSame('tay***@email.com', $s->mask('*', -13, 3)->toString());

        self::assertSame('****************', $s->mask('*', -17)->toString());
        self::assertSame('*****r@email.com', $s->mask('*', -99, 5)->toString());

        self::assertSame('taylor@email.com', $s->mask('*', 16)->toString());
        self::assertSame('taylor@email.com', $s->mask('*', 16, 99)->toString());

        self::assertSame('taylor@email.com', $s->mask('', 3)->toString());

        self::assertSame(
            'taysssssssssssss',
            $s->mask('something', 3)->toString(),
        );

        self::assertSame(
            '这是一***',
            $this->stringable('这是一段中文')->mask('*', 3)->toString(),
        );
        self::assertSame(
            '**一段中文',
            $this->stringable('这是一段中文')
                ->mask('*', 0, 2)
                ->toString(),
        );
    }

    public function testRepeat(): void {
        self::assertSame(
            'aaaaa',
            $this->stringable('a')->repeat(5)->toString(),
        );
        self::assertSame('', $this->stringable('')->repeat(5)->toString());
    }

    public function testWordCount(): void {
        self::assertEquals(2, $this->stringable('Hello, world!')->wordCount());
        self::assertEquals(
            10,
            $this->stringable(
                'Hi, this is my first contribution to the Laravel framework.',
            )
                ->wordCount(),
        );
    }

    public function testPlural(): void {
        self::assertSame(
            'Laracons',
            $this->stringable('Laracon')->plural(3)->toString(),
        );
        self::assertSame(
            'Laracon',
            $this->stringable('Laracon')->plural(1)->toString(),
        );
    }

    public function testSingular(): void {
        self::assertSame(
            'child',
            $this->stringable('children')->singular()->toString(),
        );
        self::assertSame(
            'mouse',
            $this->stringable('mice')->singular()->toString(),
        );
    }

    public function testWrap(): void {
        self::assertSame(
            'This is me!',
            $this->stringable('is')->wrap('This ', ' me!')->toString(),
        );
        self::assertSame(
            '"value"',
            $this->stringable('value')->wrap('"')->toString(),
        );
    }

    public function testUnwrap(): void {
        self::assertSame(
            'value',
            $this->stringable('"value"')->unwrap('"')->toString(),
        );
        self::assertSame(
            'bar',
            $this->stringable('foo-bar-baz')
                ->unwrap('foo-', '-baz')
                ->toString(),
        );
        self::assertSame(
            'some: "json"',
            $this->stringable('{some: "json"}')->unwrap('{', '}')->toString(),
        );
    }

    public function testToHtmlString(): void {
        self::assertEquals(
            new HtmlString('<h1>Test String</h1>'),
            $this->stringable('<h1>Test String</h1>')->toHtmlString(),
        );
    }

    public function testStripTags(): void {
        self::assertSame(
            'beforeafter',
            $this->stringable('before<br>after')->stripTags()->toString(),
        );
        self::assertSame(
            'before<br>after',
            $this->stringable('before<br>after')->stripTags('<br>')->toString(),
        );
        self::assertSame(
            'before<br>after',
            $this->stringable('<strong>before</strong><br>after')
                ->stripTags('<br>')
                ->toString(),
        );
        self::assertSame(
            '<strong>before</strong><br>after',
            $this->stringable('<strong>before</strong><br>after')
                ->stripTags('<br><strong>')
                ->toString(),
        );
    }

    public function testReplaceMatches(): void {
        $stringable = $this->stringable('Hello world!');
        $result = $stringable->replaceMatches(
            '/world/',
            $match ==> HStr\uppercase($match[0] ?? ''),
        );

        self::assertSame('Hello WORLD!', $result->value());

        $stringable = $this->stringable('apple orange apple');
        $result = $stringable->replaceMatches('/apple/', 'fruit', 1);

        self::assertSame('fruit orange apple', $result->value());
    }

    public function testScan(): void {
        self::assertSame(
            vec[123456],
            vec($this->stringable('SN/123456')->scan('SN/%d')->all()),
        );
        self::assertSame(
            vec['Otwell', 'Taylor'],
            vec($this->stringable('Otwell, Taylor')->scan('%[^,],%s')->all()),
        );
        self::assertSame(
            vec['filename', 'jpg'],
            vec($this->stringable('filename.jpg')->scan('%[^.].%s')->all()),
        );
    }

    public function testGet(): void {
        self::assertSame('foo', $this->stringable('foo')->value());
        self::assertSame('foo', $this->stringable('foo')->toString());
    }

    public function testExactly(): void {
        self::assertTrue(
            $this->stringable('foo')->exactly($this->stringable('foo')),
        );
        self::assertTrue($this->stringable('foo')->exactly('foo'));

        self::assertFalse(
            $this->stringable('Foo')->exactly($this->stringable('foo')),
        );
        self::assertFalse($this->stringable('Foo')->exactly('foo'));
        self::assertFalse($this->stringable('[]')->exactly(vec[]));
        self::assertFalse($this->stringable('0')->exactly(0));
    }

    public function testInitials(): void {
        self::assertSame(
            'TO',
            $this->stringable('Taylor Otwell')->initials()->value(),
        );
        self::assertSame(
            'to',
            $this->stringable('taylor otwell')->initials()->value(),
        );
        self::assertSame(
            'TO',
            $this->stringable('taylor otwell')->initials(true)->value(),
        );
        self::assertSame(
            'JB',
            $this->stringable('james bond')->initials(true)->value(),
        );
    }

    public function testToInteger(): void {
        self::assertSame(123, $this->stringable('123')->toInteger());
        self::assertSame(456, $this->stringable('456')->toInteger());
        self::assertSame(78, $this->stringable('078')->toInteger());
        self::assertSame(901, $this->stringable(' 901')->toInteger());
        self::assertSame(0, $this->stringable('nan')->toInteger());
        self::assertSame(1, $this->stringable('1ab')->toInteger());
        self::assertSame(2, $this->stringable('2_000')->toInteger());
    }

    public function testToFloat(): void {
        self::assertSame(1.23, $this->stringable('1.23')->toFloat());
        self::assertSame(45.6, $this->stringable('45.6')->toFloat());
        self::assertSame(.6, $this->stringable('.6')->toFloat());
        self::assertSame(0.78, $this->stringable('0.78')->toFloat());
        self::assertSame(90.1, $this->stringable(' 90.1')->toFloat());
        self::assertSame(0.0, $this->stringable('nan')->toFloat());
        self::assertSame(1.0, $this->stringable('1.ab')->toFloat());
        self::assertSame(1e3, $this->stringable('1e3')->toFloat());
    }

    public function testBooleanMethod(): void {
        self::assertTrue($this->stringable('1')->toBoolean());
        self::assertTrue($this->stringable('true')->toBoolean());
        self::assertFalse($this->stringable('false')->toBoolean());
        self::assertTrue($this->stringable('1')->toBoolean());
        self::assertFalse($this->stringable('0')->toBoolean());
        self::assertTrue($this->stringable('on')->toBoolean());
        self::assertFalse($this->stringable('off')->toBoolean());
        self::assertTrue($this->stringable('yes')->toBoolean());
        self::assertFalse($this->stringable('no')->toBoolean());
    }

    public function testNumbers(): void {
        self::assertSame(
            '5551234567',
            $this->stringable('(555) 123-4567')->numbers()->toString(),
        );
    }

    public function testToUri(): void {
        $sentence =
            'Laravel is a PHP framework. You can access the docs in: {https://laravel.com/docs}';

        $uri = $this->stringable($sentence)->between('{', '}')->toUri();

        self::assertInstanceOf(Uri::class, $uri);
        self::assertSame('https://laravel.com/docs', $uri->toString());
        self::assertSame('https://laravel.com/docs', $uri->toHtml());
    }

    public function testToBase64(): void {
        self::assertSame(
            \base64_encode('foo'),
            $this->stringable('foo')->toBase64()->toString(),
        );
        self::assertSame(
            \base64_encode('foobar'),
            $this->stringable('foobar')->toBase64()->toString(),
        );
        self::assertSame(
            \base64_encode('foobarbaz'),
            $this->stringable('foobarbaz')->toBase64()->toString(),
        );
    }

    public function testFromBase64(): void {
        self::assertSame(
            'foo',
            $this->stringable(\base64_encode('foo'))->fromBase64()->toString(),
        );
        self::assertSame(
            'foobar',
            $this->stringable(\base64_encode('foobar'))
                ->fromBase64(true)
                ->toString(),
        );
        self::assertSame(
            'foobarbaz',
            $this->stringable(\base64_encode('foobarbaz'))
                ->fromBase64()
                ->toString(),
        );
    }

    public function testHash(): void {
        self::assertSame(
            (string)\hash('md5', 'foo'),
            $this->stringable('foo')->hash('md5')->toString(),
        );
        self::assertSame(
            (string)\hash('sha1', 'foobar'),
            $this->stringable('foobar')->hash('sha1')->toString(),
        );
        self::assertSame(
            (string)\hash('sha256', 'foobarbaz'),
            $this->stringable('foobarbaz')->hash('sha256')->toString(),
        );
    }

    public function testAscii(): void {
        self::assertSame('@', $this->stringable('@')->ascii()->toString());
        self::assertSame('u', $this->stringable('ü')->ascii()->toString());
    }

    public function testTransliterate(): void {
        self::assertSame(
            'HHH',
            $this->stringable('🎂🚧🏆')->transliterate('H')->toString(),
        );
        self::assertSame(
            'Hello',
            $this->stringable('🎂')->transliterate('Hello')->toString(),
        );
    }

    public function testAsciiWithSpecificLocale(): void {
        self::assertSame(
            'h H sht Sht a A ia yo',
            $this->stringable('х Х щ Щ ъ Ъ иа йо')
                ->ascii('bg')
                ->toString(),
        );
        self::assertSame(
            'ae oe ue Ae Oe Ue',
            $this->stringable('ä ö ü Ä Ö Ü')->ascii('de')->toString(),
        );
    }

    public function testToDate(): void {
        $zone = \date_default_timezone_get();
        \date_default_timezone_set('UTC');
        try {
            $current = new \DateTimeImmutable('2020-01-01 16:30:25');

            self::assertSame(
                $current->getTimestamp(),
                $this->stringable('20-01-01 16:30:25')
                    ->toDate()
                    ->getTimestamp(),
            );
            self::assertSame(
                $current->getTimestamp(),
                $this->stringable('1577896225')->toDate('U')->getTimestamp(),
            );
            self::assertSame(
                $current->getTimestamp(),
                $this->stringable('20-01-01 13:30:25')
                    ->toDate(null, 'America/Santiago')
                    ->getTimestamp(),
            );

            self::assertSame(
                $current->format('Y-m-d'),
                $this->stringable('2020-01-01')->toDate()->format('Y-m-d'),
            );
            self::assertSame(
                '16:30:25',
                $this->stringable('16:30:25')->toDate()->format('H:i:s'),
            );
        } finally {
            \date_default_timezone_set($zone);
        }
    }

    public function testToDateThrowsException(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $this->stringable('not a date')->toDate(),
        );
    }

    public function testArrayAccess(): void {
        $str = $this->stringable('my string');
        self::assertSame('m', $str->offsetGet(0));
        self::assertSame('t', $str->offsetGet(4));
        self::assertTrue($str->offsetExists(2));
        self::assertFalse($str->offsetExists(10));

        $str->offsetSet(0, 'M');
        self::assertSame('My string', $str->toString());
        self::assertSame('g', $str->offsetGet(-1));
        self::assertThrows(\Error::class, () ==> $str->offsetUnset(0));
    }

    public function testEncryptAndDecrypt(): void {
        \Illuminate\Support\Facades\Crypt::swap(
            new \Illuminate\Encryption\Encrypter(HStr\repeat('b', 16)),
        );
        try {
            $encrypted = $this->stringable('foo')->encrypt();

            self::assertNotSame('foo', $encrypted->value());
            self::assertSame('foo', $encrypted->decrypt()->value());
        } finally {
            \Illuminate\Support\Facades\Facade::clearResolvedInstances();
        }
    }
}

<<__EntryPoint>>
async function laravel_support_stringable_test(): Awaitable<void> {
    await (new SupportStringableTest())->run();
}
