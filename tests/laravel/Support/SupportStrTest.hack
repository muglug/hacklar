namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Support\{Collection, Str, StringOrIterable};
use namespace HH\Lib\Str;

/**
 * Port of laravel/framework tests/Support/SupportStrTest.php.
 *
 * Left out, with the Str methods they cover:
 * - testMarkdown, testInlineMarkdown: CommonMark is not ported.
 * - testUuid and the five UUID factory tests (testItCanFreezeUuids,
 *   testItCanFreezeUuidsInAClosure,
 *   testItCreatesUuidsNormallyAfterFailureWithinFreezeMethod,
 *   testItCanSpecifyASequenceOfUuidsToUtilise,
 *   testItCanSpecifyAFallbackForASequence): ramsey/uuid is not ported.
 * - The five ULID factory tests (testItCanFreezeUlids,
 *   testItCanFreezeUlidsInAClosure,
 *   testItCreatesUlidsNormallyAfterFailureWithinFreezeMethod,
 *   testItCanSpecifyASequenceOfUlidsToUtilise,
 *   testItCanSpecifyAFallbackForAUlidSequence): Symfony's Ulid is not
 *   ported.
 *
 * Within ported tests: null and numeric arguments, which Hack's types
 * reject, are passed as the strings Laravel casts them to; the
 * StringableObjectStub and Str::of() arguments are their strings; cases
 * needing Str::ulid()
 * or a non-stringable object (replaceArray) are dropped, as are the UUID
 * and ULID halves of testResetFactoryState. Laravel's false results (charAt, position) are
 * null, PHP's ValueError is an InvalidArgumentException, MB_CASE_FOLD is
 * its value 3 (HHVM lacks the constant), substrReplace() returns its
 * array results as dicts, and indented heredocs are written out. The
 * named prependCount argument is positional, and testPluralPascal's
 * anonymous Countable is SupportStrTestCountable.
 */
final class SupportStrTest extends TestCase {
    public function testStringCanBeLimitedByWords(): void {
        self::assertSame('Taylor...', Str::words('Taylor Otwell', 1));
        self::assertSame('Taylor___', Str::words('Taylor Otwell', 1, '___'));
        self::assertSame('Taylor Otwell', Str::words('Taylor Otwell', 3));
        self::assertSame(
            'Taylor Otwell',
            Str::words('Taylor Otwell', -1, '...'),
        );
        self::assertSame('', Str::words('', 3, '...'));
    }

    public function testStringCanBeLimitedByWordsNonAscii(): void {
        self::assertSame('这是...', Str::words('这是 段中文', 1));
        self::assertSame('这是___', Str::words('这是 段中文', 1, '___'));
        self::assertSame(
            '这是-段中文',
            Str::words('这是-段中文', 3, '___'),
        );
        self::assertSame(
            '这是___',
            Str::words('这是     段中文', 1, '___'),
        );
    }

    public function testStringTrimmedOnlyWhereNecessary(): void {
        self::assertSame(' Taylor Otwell ', Str::words(' Taylor Otwell ', 3));
        self::assertSame(' Taylor...', Str::words(' Taylor Otwell ', 1));
    }

    public function testStringTitle(): void {
        self::assertSame(
            'Jefferson Costella',
            Str::title('jefferson costella'),
        );
        self::assertSame(
            'Jefferson Costella',
            Str::title('jefFErson coSTella'),
        );

        self::assertSame('', Str::title(''));
        self::assertSame('123 Laravel', Str::title('123 laravel'));
        self::assertSame('❤Laravel', Str::title('❤laravel'));
        self::assertSame('Laravel ❤', Str::title('laravel ❤'));
        self::assertSame('Laravel123', Str::title('laravel123'));
        self::assertSame('Laravel123', Str::title('Laravel123'));

        $longString = 'lorem ipsum '.Str\repeat('dolor sit amet ', 1000);
        $expectedResult =
            'Lorem Ipsum Dolor Sit Amet '.Str\repeat('Dolor Sit Amet ', 999);
        self::assertSame($expectedResult, Str::title($longString));
    }

    public function testStringHeadline(): void {
        self::assertSame(
            'Jefferson Costella',
            Str::headline('jefferson costella'),
        );
        self::assertSame(
            'Jefferson Costella',
            Str::headline('jefFErson coSTella'),
        );
        self::assertSame(
            'Jefferson Costella Uses Laravel',
            Str::headline('jefferson_costella uses-_Laravel'),
        );
        self::assertSame(
            'Jefferson Costella Uses Laravel',
            Str::headline('jefferson_costella uses__Laravel'),
        );

        self::assertSame(
            'Laravel P H P Framework',
            Str::headline('laravel_p_h_p_framework'),
        );
        self::assertSame(
            'Laravel P H P Framework',
            Str::headline('laravel _p _h _p _framework'),
        );
        self::assertSame(
            'Laravel Php Framework',
            Str::headline('laravel_php_framework'),
        );
        self::assertSame(
            'Laravel Ph P Framework',
            Str::headline('laravel-phP-framework'),
        );
        self::assertSame(
            'Laravel Php Framework',
            Str::headline('laravel  -_-  php   -_-   framework   '),
        );

        self::assertSame('Foo Bar', Str::headline('fooBar'));
        self::assertSame('Foo Bar', Str::headline('foo_bar'));
        self::assertSame('Foo Bar Baz', Str::headline('foo-barBaz'));
        self::assertSame('Foo Bar Baz', Str::headline('foo-bar_baz'));

        self::assertSame(
            'Öffentliche Überraschungen',
            Str::headline('öffentliche-überraschungen'),
        );
        self::assertSame(
            'Öffentliche Überraschungen',
            Str::headline('-_öffentliche_überraschungen_-'),
        );
        self::assertSame(
            'Öffentliche Überraschungen',
            Str::headline('-öffentliche überraschungen'),
        );

        self::assertSame('Sind Öde Und So', Str::headline('sindÖdeUndSo'));

        self::assertSame(
            '❤ Multi Byte ☆',
            Str::headline('❤_multiByte-☆'),
        );

        self::assertSame('Orwell 1984', Str::headline('orwell 1984'));
        self::assertSame('Orwell 1984', Str::headline('orwell   1984'));
        self::assertSame('Orwell 1984', Str::headline('-orwell-1984 -'));
        self::assertSame('Orwell 1984', Str::headline(' orwell_- 1984 '));

        self::assertSame('Laravel Rocks!', Str::headline('laravel rocks!'));
    }

    public function testStringInitials(): void {
        self::assertSame('jb', Str::initials('james bond'));
        self::assertSame('jb', Str::initials(' james bond'));
        self::assertSame('jb', Str::initials('james  bond'));

        self::assertSame('JB', Str::initials('James Bond'));

        self::assertSame('JB', Str::initials('james bond', true));

        self::assertSame(
            'JBLL',
            Str::initials('james bond loves laravel', true),
        );

        self::assertSame('❤M☆', Str::initials('❤ MULTIByte ☆'));

        self::assertSame('lr', Str::initials('laravel rocks!'));
        self::assertSame('LR', Str::initials('laravel rocks!', true));
    }

    public function testStringApa(): void {
        self::assertSame('Tom and Jerry', Str::apa('tom and jerry'));
        self::assertSame('Tom and Jerry', Str::apa('TOM AND JERRY'));
        self::assertSame('Tom and Jerry', Str::apa('Tom And Jerry'));

        self::assertSame('Back to the Future', Str::apa('back to the future'));
        self::assertSame('Back to the Future', Str::apa('BACK TO THE FUTURE'));
        self::assertSame('Back to the Future', Str::apa('Back To The Future'));

        self::assertSame('This, Then That', Str::apa('this, then that'));
        self::assertSame('This, Then That', Str::apa('THIS, THEN THAT'));
        self::assertSame('This, Then That', Str::apa('This, Then That'));

        self::assertSame('Bond. James Bond.', Str::apa('bond. james bond.'));
        self::assertSame('Bond. James Bond.', Str::apa('BOND. JAMES BOND.'));
        self::assertSame('Bond. James Bond.', Str::apa('Bond. James Bond.'));

        self::assertSame('Self-Report', Str::apa('self-report'));
        self::assertSame('Self-Report', Str::apa('Self-report'));
        self::assertSame('Self-Report', Str::apa('SELF-REPORT'));

        self::assertSame(
            'As the World Turns, So Are the Days of Our Lives',
            Str::apa('as the world turns, so are the days of our lives'),
        );
        self::assertSame(
            'As the World Turns, So Are the Days of Our Lives',
            Str::apa('AS THE WORLD TURNS, SO ARE THE DAYS OF OUR LIVES'),
        );
        self::assertSame(
            'As the World Turns, So Are the Days of Our Lives',
            Str::apa('As The World Turns, So Are The Days Of Our Lives'),
        );

        self::assertSame(
            'To Kill a Mockingbird',
            Str::apa('to kill a mockingbird'),
        );
        self::assertSame(
            'To Kill a Mockingbird',
            Str::apa('TO KILL A MOCKINGBIRD'),
        );
        self::assertSame(
            'To Kill a Mockingbird',
            Str::apa('To Kill A Mockingbird'),
        );

        self::assertSame(
            'Être Écrivain Commence par Être un Lecteur.',
            Str::apa('Être écrivain commence par être un lecteur.'),
        );
        self::assertSame(
            'Être Écrivain Commence par Être un Lecteur.',
            Str::apa('Être Écrivain Commence par Être un Lecteur.'),
        );
        self::assertSame(
            'Être Écrivain Commence par Être un Lecteur.',
            Str::apa('ÊTRE ÉCRIVAIN COMMENCE PAR ÊTRE UN LECTEUR.'),
        );

        self::assertSame("C'est-à-Dire.", Str::apa("c'est-à-dire."));
        self::assertSame("C'est-à-Dire.", Str::apa("C'est-à-Dire."));
        self::assertSame("C'est-à-Dire.", Str::apa("C'EsT-À-DIRE."));

        self::assertSame(
            'Устное Слово – Не Воробей. Как Только Он Вылетит, Его Не Поймаешь.',
            Str::apa(
                'устное слово – не воробей. как только он вылетит, его не поймаешь.',
            ),
        );
        self::assertSame(
            'Устное Слово – Не Воробей. Как Только Он Вылетит, Его Не Поймаешь.',
            Str::apa(
                'Устное Слово – Не Воробей. Как Только Он Вылетит, Его Не Поймаешь.',
            ),
        );
        self::assertSame(
            'Устное Слово – Не Воробей. Как Только Он Вылетит, Его Не Поймаешь.',
            Str::apa(
                'УСТНОЕ СЛОВО – НЕ ВОРОБЕЙ. КАК ТОЛЬКО ОН ВЫЛЕТИТ, ЕГО НЕ ПОЙМАЕШЬ.',
            ),
        );

        self::assertSame('❤ Multibyte ☆', Str::apa('❤ MULTIByte ☆'));

        self::assertSame('Laravel Rocks!', Str::apa('Laravel Rocks!'));
        self::assertSame('Laravel Rocks!', Str::apa('Laravel rocks!'));
        self::assertSame('Laravel Rocks!', Str::apa('LARAVEL ROCKS!'));

        self::assertSame('', Str::apa(''));
        self::assertSame('   ', Str::apa('   '));
    }

    public function testStringWithoutWordsDoesntProduceError(): void {
        $nbsp = "\xC2\xA0";
        self::assertSame(' ', Str::words(' '));
        self::assertEquals($nbsp, Str::words($nbsp));
        self::assertSame('   ', Str::words('   '));
        self::assertSame("\t\t\t", Str::words("\t\t\t"));
    }

    public function testStartsWith(): void {
        self::assertTrue(Str::startsWith('jason', 'jas'));
        self::assertTrue(Str::startsWith('jason', 'jason'));
        self::assertTrue(Str::startsWith('jason', vec['jas']));
        self::assertTrue(Str::startsWith('jason', vec['day', 'jas']));
        self::assertTrue(
            Str::startsWith('jason', new Collection(vec['day', 'jas'])),
        );
        self::assertFalse(Str::startsWith('jason', 'day'));
        self::assertFalse(Str::startsWith('jason', vec['day']));
        self::assertFalse(Str::startsWith('jason', ''));
        self::assertFalse(Str::startsWith('jason', vec['']));
        self::assertFalse(Str::startsWith('0123', vec['']));
        self::assertTrue(Str::startsWith('0123', '0'));
        self::assertFalse(Str::startsWith('jason', 'J'));
        self::assertFalse(Str::startsWith('jason', ''));
        self::assertFalse(Str::startsWith('', ''));
        self::assertFalse(Str::startsWith('7', ' 7'));
        self::assertTrue(Str::startsWith('7a', '7'));
        self::assertTrue(Str::startsWith('7a', '7'));
        self::assertTrue(Str::startsWith('7.12a', '7.12'));
        self::assertFalse(Str::startsWith('7.12a', '7.13'));
        self::assertTrue(Str::startsWith('7.123', '7'));
        self::assertTrue(Str::startsWith('7.123', '7.12'));
        self::assertFalse(Str::startsWith('7.123', '7.13'));
        self::assertFalse(Str::startsWith('', 'Marc'));
        // Test for multibyte string support
        self::assertTrue(Str::startsWith('Jönköping', 'Jö'));
        self::assertTrue(Str::startsWith('Malmö', 'Malmö'));
        self::assertFalse(Str::startsWith('Jönköping', 'Jonko'));
        self::assertFalse(Str::startsWith('Malmö', 'Malmo'));
        self::assertTrue(Str::startsWith('你好', '你'));
        self::assertFalse(Str::startsWith('你好', '好'));
        self::assertFalse(Str::startsWith('你好', 'a'));
    }

    public function testDoesntStartWith(): void {
        self::assertFalse(Str::doesntStartWith('jason', 'jas'));
        self::assertFalse(Str::doesntStartWith('jason', 'jason'));
        self::assertFalse(Str::doesntStartWith('jason', vec['jas']));
        self::assertFalse(Str::doesntStartWith('jason', vec['day', 'jas']));
        self::assertFalse(
            Str::doesntStartWith('jason', new Collection(vec['day', 'jas'])),
        );
        self::assertTrue(Str::doesntStartWith('jason', 'day'));
        self::assertTrue(Str::doesntStartWith('jason', vec['day']));
        self::assertTrue(Str::doesntStartWith('jason', ''));
        self::assertTrue(Str::doesntStartWith('jason', vec['']));
        self::assertTrue(Str::doesntStartWith('0123', vec['']));
        self::assertFalse(Str::doesntStartWith('0123', '0'));
        self::assertTrue(Str::doesntStartWith('jason', 'J'));
        self::assertTrue(Str::doesntStartWith('jason', ''));
        self::assertTrue(Str::doesntStartWith('', ''));
        self::assertTrue(Str::doesntStartWith('7', ' 7'));
        self::assertFalse(Str::doesntStartWith('7a', '7'));
        self::assertFalse(Str::doesntStartWith('7a', '7'));
        self::assertFalse(Str::doesntStartWith('7.12a', '7.12'));
        self::assertTrue(Str::doesntStartWith('7.12a', '7.13'));
        self::assertFalse(Str::doesntStartWith('7.123', '7'));
        self::assertFalse(Str::doesntStartWith('7.123', '7.12'));
        self::assertTrue(Str::doesntStartWith('7.123', '7.13'));
        self::assertTrue(Str::doesntStartWith('', 'Marc'));
        // Test for multibyte string support
        self::assertFalse(Str::doesntStartWith('Jönköping', 'Jö'));
        self::assertFalse(Str::doesntStartWith('Malmö', 'Malmö'));
        self::assertTrue(Str::doesntStartWith('Jönköping', 'Jonko'));
        self::assertTrue(Str::doesntStartWith('Malmö', 'Malmo'));
        self::assertFalse(Str::doesntStartWith('你好', '你'));
        self::assertTrue(Str::doesntStartWith('你好', '好'));
        self::assertTrue(Str::doesntStartWith('你好', 'a'));
    }

    public function testEndsWith(): void {
        self::assertTrue(Str::endsWith('jason', 'on'));
        self::assertTrue(Str::endsWith('jason', 'jason'));
        self::assertTrue(Str::endsWith('jason', vec['on']));
        self::assertTrue(Str::endsWith('jason', vec['no', 'on']));
        self::assertTrue(
            Str::endsWith('jason', new Collection(vec['no', 'on'])),
        );
        self::assertFalse(Str::endsWith('jason', 'no'));
        self::assertFalse(Str::endsWith('jason', vec['no']));
        self::assertFalse(Str::endsWith('jason', ''));
        self::assertFalse(Str::endsWith('', ''));
        self::assertFalse(Str::endsWith('jason', vec['']));
        self::assertFalse(Str::endsWith('jason', ''));
        self::assertFalse(Str::endsWith('jason', 'N'));
        self::assertFalse(Str::endsWith('7', ' 7'));
        self::assertTrue(Str::endsWith('a7', '7'));
        self::assertTrue(Str::endsWith('a7', '7'));
        self::assertTrue(Str::endsWith('a7.12', '7.12'));
        self::assertFalse(Str::endsWith('a7.12', '7.13'));
        self::assertTrue(Str::endsWith('0.27', '7'));
        self::assertTrue(Str::endsWith('0.27', '0.27'));
        self::assertFalse(Str::endsWith('0.27', '8'));
        self::assertFalse(Str::endsWith('', 'Marc'));
        // Test for multibyte string support
        self::assertTrue(Str::endsWith('Jönköping', 'öping'));
        self::assertTrue(Str::endsWith('Malmö', 'mö'));
        self::assertFalse(Str::endsWith('Jönköping', 'oping'));
        self::assertFalse(Str::endsWith('Malmö', 'mo'));
        self::assertTrue(Str::endsWith('你好', '好'));
        self::assertFalse(Str::endsWith('你好', '你'));
        self::assertFalse(Str::endsWith('你好', 'a'));
    }

    public function testDoesntEndWith(): void {
        self::assertFalse(Str::doesntEndWith('jason', 'on'));
        self::assertFalse(Str::doesntEndWith('jason', 'jason'));
        self::assertFalse(Str::doesntEndWith('jason', vec['on']));
        self::assertFalse(Str::doesntEndWith('jason', vec['no', 'on']));
        self::assertFalse(
            Str::doesntEndWith('jason', new Collection(vec['no', 'on'])),
        );
        self::assertTrue(Str::doesntEndWith('jason', 'no'));
        self::assertTrue(Str::doesntEndWith('jason', vec['no']));
        self::assertTrue(Str::doesntEndWith('jason', ''));
        self::assertTrue(Str::doesntEndWith('', ''));
        self::assertTrue(Str::doesntEndWith('jason', vec['']));
        self::assertTrue(Str::doesntEndWith('jason', ''));
        self::assertTrue(Str::doesntEndWith('jason', 'N'));
        self::assertTrue(Str::doesntEndWith('7', ' 7'));
        self::assertFalse(Str::doesntEndWith('a7', '7'));
        self::assertFalse(Str::doesntEndWith('a7', '7'));
        self::assertFalse(Str::doesntEndWith('a7.12', '7.12'));
        self::assertTrue(Str::doesntEndWith('a7.12', '7.13'));
        self::assertFalse(Str::doesntEndWith('0.27', '7'));
        self::assertFalse(Str::doesntEndWith('0.27', '0.27'));
        self::assertTrue(Str::doesntEndWith('0.27', '8'));
        self::assertTrue(Str::doesntEndWith('', 'Marc'));
        // Test for multibyte string support
        self::assertFalse(Str::doesntEndWith('Jönköping', 'öping'));
        self::assertFalse(Str::doesntEndWith('Malmö', 'mö'));
        self::assertTrue(Str::doesntEndWith('Jönköping', 'oping'));
        self::assertTrue(Str::doesntEndWith('Malmö', 'mo'));
        self::assertFalse(Str::doesntEndWith('你好', '好'));
        self::assertTrue(Str::doesntEndWith('你好', '你'));
        self::assertTrue(Str::doesntEndWith('你好', 'a'));
    }

    public function testStrExcerpt(): void {
        self::assertSame(
            '...is a beautiful morn...',
            Str::excerpt(
                'This is a beautiful morning',
                'beautiful',
                shape('radius' => 5),
            ),
        );
        self::assertSame(
            'This is a...',
            Str::excerpt(
                'This is a beautiful morning',
                'this',
                shape('radius' => 5),
            ),
        );
        self::assertSame(
            '...iful morning',
            Str::excerpt(
                'This is a beautiful morning',
                'morning',
                shape('radius' => 5),
            ),
        );
        self::assertNull(Str::excerpt('This is a beautiful morning', 'day'));
        self::assertSame(
            '...is a beautiful! mor...',
            Str::excerpt(
                'This is a beautiful! morning',
                'Beautiful',
                shape('radius' => 5),
            ),
        );
        self::assertSame(
            '...is a beautiful? mor...',
            Str::excerpt(
                'This is a beautiful? morning',
                'beautiful',
                shape('radius' => 5),
            ),
        );
        self::assertSame('', Str::excerpt('', '', shape('radius' => 0)));
        self::assertSame('a', Str::excerpt('a', 'a', shape('radius' => 0)));
        self::assertSame(
            '...b...',
            Str::excerpt('abc', 'B', shape('radius' => 0)),
        );
        self::assertSame('abc', Str::excerpt('abc', 'b', shape('radius' => 1)));
        self::assertSame(
            'abc...',
            Str::excerpt('abcd', 'b', shape('radius' => 1)),
        );
        self::assertSame(
            '...abc',
            Str::excerpt('zabc', 'b', shape('radius' => 1)),
        );
        self::assertSame(
            '...abc...',
            Str::excerpt('zabcd', 'b', shape('radius' => 1)),
        );
        self::assertSame(
            'zabcd',
            Str::excerpt('zabcd', 'b', shape('radius' => 2)),
        );
        self::assertSame(
            'zabcd',
            Str::excerpt('  zabcd  ', 'b', shape('radius' => 4)),
        );
        self::assertSame(
            '...abc...',
            Str::excerpt('z  abc  d', 'b', shape('radius' => 1)),
        );
        self::assertSame(
            '[...]is a beautiful morn[...]',
            Str::excerpt(
                'This is a beautiful morning',
                'beautiful',
                shape('omission' => '[...]', 'radius' => 5),
            ),
        );
        self::assertSame(
            'This is the ultimate supercalifragilisticexpialidocious very looooooooooooooooooong looooooooooooong beautiful morning with amazing sunshine and awesome tempera[...]',
            Str::excerpt(
                'This is the ultimate supercalifragilisticexpialidocious very looooooooooooooooooong looooooooooooong beautiful morning with amazing sunshine and awesome temperatures. So what are you gonna do about it?',
                'very',
                shape('omission' => '[...]'),
            ),
        );

        self::assertSame(
            '...y...',
            Str::excerpt('taylor', 'y', shape('radius' => 0)),
        );
        self::assertSame(
            '...ayl...',
            Str::excerpt('taylor', 'Y', shape('radius' => 1)),
        );
        self::assertSame(
            '<div> The article description </div>',
            Str::excerpt('<div> The article description </div>', 'article'),
        );
        self::assertSame(
            '...The article desc...',
            Str::excerpt(
                '<div> The article description </div>',
                'article',
                shape('radius' => 5),
            ),
        );
        self::assertSame(
            'The article description',
            Str::excerpt(
                (string)\strip_tags('<div> The article description </div>'),
                'article',
            ),
        );
        self::assertSame('', Str::excerpt(''));
        self::assertSame('', Str::excerpt(''));
        self::assertSame('', Str::excerpt('', ''));
        self::assertSame(
            'T...',
            Str::excerpt('The article description', '', shape('radius' => 1)),
        );
        self::assertSame(
            'The arti...',
            Str::excerpt('The article description', '', shape('radius' => 8)),
        );
        self::assertSame('', Str::excerpt(' '));
        self::assertSame(
            'The arti...',
            Str::excerpt('The article description', ' ', shape('radius' => 4)),
        );
        self::assertSame(
            '...cle description',
            Str::excerpt(
                'The article description',
                'description',
                shape('radius' => 4),
            ),
        );
        self::assertSame(
            'T...',
            Str::excerpt('The article description', 'T', shape('radius' => 0)),
        );
        self::assertSame(
            'What i?',
            Str::excerpt(
                'What is the article?',
                'What',
                shape('radius' => 2, 'omission' => '?'),
            ),
        );

        self::assertSame(
            '...ö - 二 sān 大åè...',
            Str::excerpt(
                'åèö - 二 sān 大åèö',
                '二 sān',
                shape('radius' => 4),
            ),
        );
        self::assertSame(
            'åèö - 二...',
            Str::excerpt(
                'åèö - 二 sān 大åèö',
                'åèö',
                shape('radius' => 4),
            ),
        );
        self::assertSame(
            'åèö - 二 sān 大åèö',
            Str::excerpt(
                'åèö - 二 sān 大åèö',
                'åèö - 二 sān 大åèö',
                shape('radius' => 4),
            ),
        );
        self::assertSame(
            'åèö - 二 sān 大åèö',
            Str::excerpt(
                'åèö - 二 sān 大åèö',
                'åèö - 二 sān 大åèö',
                shape('radius' => 4),
            ),
        );
        self::assertSame(
            '...༼...',
            Str::excerpt('㏗༼㏗', '༼', shape('radius' => 0)),
        );
        self::assertSame(
            '...༼...',
            Str::excerpt('㏗༼㏗', '༼', shape('radius' => 0)),
        );
        self::assertSame(
            '...ocê e...',
            Str::excerpt('Como você está', 'ê', shape('radius' => 2)),
        );
        self::assertSame(
            '...ocê e...',
            Str::excerpt('Como você está', 'Ê', shape('radius' => 2)),
        );
        self::assertSame(
            'João...',
            Str::excerpt('João Antônio ', 'jo', shape('radius' => 2)),
        );
        self::assertSame(
            'João Antô...',
            Str::excerpt('João Antônio', 'JOÃO', shape('radius' => 5)),
        );
        self::assertNull(Str::excerpt('', '/'));
    }

    public function testStrBefore(): void {
        self::assertSame('han', Str::before('hannah', 'nah'));
        self::assertSame('ha', Str::before('hannah', 'n'));
        self::assertSame('ééé ', Str::before('ééé hannah', 'han'));
        self::assertSame('hannah', Str::before('hannah', 'xxxx'));
        self::assertSame('hannah', Str::before('hannah', ''));
        self::assertSame('han', Str::before('han0nah', '0'));
        self::assertSame('han', Str::before('han0nah', '0'));
        self::assertSame('han', Str::before('han2nah', '2'));
        self::assertSame('', Str::before('', ''));
        self::assertSame('', Str::before('', 'a'));
        self::assertSame('', Str::before('a', 'a'));
        self::assertSame('foo', Str::before('foo@bar.com', '@'));
        self::assertSame('foo', Str::before('foo@@bar.com', '@'));
        self::assertSame('', Str::before('@foo@bar.com', '@'));
    }

    public function testStrBeforeLast(): void {
        self::assertSame('yve', Str::beforeLast('yvette', 'tte'));
        self::assertSame('yvet', Str::beforeLast('yvette', 't'));
        self::assertSame('ééé ', Str::beforeLast('ééé yvette', 'yve'));
        self::assertSame('', Str::beforeLast('yvette', 'yve'));
        self::assertSame('yvette', Str::beforeLast('yvette', 'xxxx'));
        self::assertSame('yvette', Str::beforeLast('yvette', ''));
        self::assertSame('yv0et', Str::beforeLast('yv0et0te', '0'));
        self::assertSame('yv0et', Str::beforeLast('yv0et0te', '0'));
        self::assertSame('yv2et', Str::beforeLast('yv2et2te', '2'));
        self::assertSame('', Str::beforeLast('', 'test'));
        self::assertSame('', Str::beforeLast('yvette', 'yvette'));
        self::assertSame('laravel', Str::beforeLast('laravel framework', ' '));
        self::assertSame('yvette', Str::beforeLast("yvette\tyv0et0te", "\t"));
    }

    public function testStrBetween(): void {
        self::assertSame('abc', Str::between('abc', '', 'c'));
        self::assertSame('abc', Str::between('abc', 'a', ''));
        self::assertSame('abc', Str::between('abc', '', ''));
        self::assertSame('b', Str::between('abc', 'a', 'c'));
        self::assertSame('b', Str::between('dddabc', 'a', 'c'));
        self::assertSame('b', Str::between('abcddd', 'a', 'c'));
        self::assertSame('b', Str::between('dddabcddd', 'a', 'c'));
        self::assertSame('nn', Str::between('hannah', 'ha', 'ah'));
        self::assertSame('a]ab[b', Str::between('[a]ab[b]', '[', ']'));
        self::assertSame('foo', Str::between('foofoobar', 'foo', 'bar'));
        self::assertSame('bar', Str::between('foobarbar', 'foo', 'bar'));
        self::assertSame('234', Str::between('12345', '1', '5'));
        self::assertSame('45', Str::between('123456789', '123', '6789'));
        self::assertSame('nothing', Str::between('nothing', 'foo', 'bar'));
    }

    public function testStrBetweenFirst(): void {
        self::assertSame('abc', Str::betweenFirst('abc', '', 'c'));
        self::assertSame('abc', Str::betweenFirst('abc', 'a', ''));
        self::assertSame('abc', Str::betweenFirst('abc', '', ''));
        self::assertSame('b', Str::betweenFirst('abc', 'a', 'c'));
        self::assertSame('b', Str::betweenFirst('dddabc', 'a', 'c'));
        self::assertSame('b', Str::betweenFirst('abcddd', 'a', 'c'));
        self::assertSame('b', Str::betweenFirst('dddabcddd', 'a', 'c'));
        self::assertSame('nn', Str::betweenFirst('hannah', 'ha', 'ah'));
        self::assertSame('a', Str::betweenFirst('[a]ab[b]', '[', ']'));
        self::assertSame('foo', Str::betweenFirst('foofoobar', 'foo', 'bar'));
        self::assertSame('', Str::betweenFirst('foobarbar', 'foo', 'bar'));
    }

    public function testStrAfter(): void {
        self::assertSame('nah', Str::after('hannah', 'han'));
        self::assertSame('nah', Str::after('hannah', 'n'));
        self::assertSame('nah', Str::after('ééé hannah', 'han'));
        self::assertSame('hannah', Str::after('hannah', 'xxxx'));
        self::assertSame('hannah', Str::after('hannah', ''));
        self::assertSame('nah', Str::after('han0nah', '0'));
        self::assertSame('nah', Str::after('han0nah', '0'));
        self::assertSame('nah', Str::after('han2nah', '2'));
    }

    public function testStrAfterLast(): void {
        self::assertSame('tte', Str::afterLast('yvette', 'yve'));
        self::assertSame('e', Str::afterLast('yvette', 't'));
        self::assertSame('e', Str::afterLast('ééé yvette', 't'));
        self::assertSame('', Str::afterLast('yvette', 'tte'));
        self::assertSame('yvette', Str::afterLast('yvette', 'xxxx'));
        self::assertSame('yvette', Str::afterLast('yvette', ''));
        self::assertSame('te', Str::afterLast('yv0et0te', '0'));
        self::assertSame('te', Str::afterLast('yv0et0te', '0'));
        self::assertSame('te', Str::afterLast('yv2et2te', '2'));
        self::assertSame('foo', Str::afterLast('----foo', '---'));
        // Test with multibyte characters in search string
        self::assertSame('', Str::afterLast('café au café', 'café'));
        self::assertSame(
            '',
            Str::afterLast(
                'こんにちは世界こんにちは',
                'こんにちは',
            ),
        );
    }

    <<DataProvider('strContainsProvider')>>
    public function testStrContains(
        string $haystack,
        StringOrIterable $needles,
        bool $expected,
        bool $ignoreCase = false,
    ): void {
        self::assertEquals(
            $expected,
            Str::contains($haystack, $needles, $ignoreCase),
        );
    }

    <<DataProvider('strContainsAllProvider')>>
    public function testStrContainsAll(
        string $haystack,
        Traversable<string> $needles,
        bool $expected,
        bool $ignoreCase = false,
    ): void {
        self::assertEquals(
            $expected,
            Str::containsAll($haystack, $needles, $ignoreCase),
        );
    }

    <<DataProvider('strDoesntContainProvider')>>
    public function testStrDoesntContain(
        string $haystack,
        StringOrIterable $needles,
        bool $expected,
        bool $ignoreCase = false,
    ): void {
        self::assertEquals(
            $expected,
            Str::doesntContain($haystack, $needles, $ignoreCase),
        );
    }

    public function testConvertCase(): void {
        // Upper Case Conversion
        self::assertSame('HELLO', Str::convertCase('hello', \MB_CASE_UPPER));
        self::assertSame('WORLD', Str::convertCase('WORLD', \MB_CASE_UPPER));

        // Lower Case Conversion
        self::assertSame('hello', Str::convertCase('HELLO', \MB_CASE_LOWER));
        self::assertSame('world', Str::convertCase('WORLD', \MB_CASE_LOWER));

        // Case Folding
        self::assertSame('hello', Str::convertCase('HeLLo', 3));
        self::assertSame('world', Str::convertCase('WoRLD', 3));

        // Multi-byte String
        self::assertSame(
            'ÜÖÄ',
            Str::convertCase('üöä', \MB_CASE_UPPER, 'UTF-8'),
        );
        self::assertSame(
            'üöä',
            Str::convertCase('ÜÖÄ', \MB_CASE_LOWER, 'UTF-8'),
        );

        // Unsupported Mode
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> Str::convertCase('Hello', -1),
        );
    }

    public function testDedup(): void {
        self::assertSame(
            ' laravel php framework ',
            Str::deduplicate(' laravel   php  framework '),
        );
        self::assertSame('what', Str::deduplicate('whaaat', 'a'));
        self::assertSame(
            '/some/odd/path/',
            Str::deduplicate('/some//odd//path/', '/'),
        );
        self::assertSame('ムだム', Str::deduplicate('ムだだム', 'だ'));
        self::assertSame(
            ' laravel forever ',
            Str::deduplicate(' laravell    foreverrr  ', vec[' ', 'l', 'r']),
        );
    }

    public function testParseCallback(): void {
        self::assertEquals(
            vec['Class', 'method'],
            Str::parseCallback('Class@method'),
        );
        self::assertEquals(
            vec['Class', 'method'],
            Str::parseCallback('Class@method', 'foo'),
        );
        self::assertEquals(
            vec['Class', 'foo'],
            Str::parseCallback('Class', 'foo'),
        );
        self::assertEquals(vec['Class', null], Str::parseCallback('Class'));

        $anonymous = 'Class@anonymous'."\0".'/laravel/382.php:8$2ec';
        self::assertEquals(
            vec[$anonymous, 'method'],
            Str::parseCallback($anonymous.'@method'),
        );
        self::assertEquals(
            vec[$anonymous, 'method'],
            Str::parseCallback($anonymous.'@method', 'foo'),
        );
        self::assertEquals(
            vec[$anonymous, 'foo'],
            Str::parseCallback($anonymous, 'foo'),
        );
        self::assertEquals(
            vec[$anonymous, null],
            Str::parseCallback($anonymous),
        );
    }

    public function testStringAscii(): void {
        self::assertSame('@', Str::ascii('@'));
        self::assertSame('u', Str::ascii('ü'));
        self::assertSame('', Str::ascii(''));
        self::assertSame('a!2e', Str::ascii('a!2ë'));
    }

    public function testStringAsciiWithSpecificLocale(): void {
        self::assertSame(
            'h H sht Sht a A ia yo',
            Str::ascii('х Х щ Щ ъ Ъ иа йо', 'bg'),
        );
        self::assertSame(
            'ae oe ue Ae Oe Ue',
            Str::ascii('ä ö ü Ä Ö Ü', 'de'),
        );
    }

    public function specialCharacterProvider(): vec<vec<mixed>> {
        return vec[
            vec[
                'ⓐⓑⓒⓓⓔⓕⓖⓗⓘⓙⓚⓛⓜⓝⓞⓟⓠⓡⓢⓣⓤⓥⓦⓧⓨⓩ',
                'abcdefghijklmnopqrstuvwxyz',
            ],
            vec[
                '⓪①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳',
                '01234567891011121314151617181920',
            ],
            vec['⓵⓶⓷⓸⓹⓺⓻⓼⓽⓾', '12345678910'],
            vec['⓿⓫⓬⓭⓮⓯⓰⓱⓲⓳⓴', '011121314151617181920'],
            vec[
                'ⓣⓔⓢⓣ@ⓛⓐⓡⓐⓥⓔⓛ.ⓒⓞⓜ',
                'test@laravel.com',
            ],
            vec['🎂', '?'],
            vec['abcdefghijklmnopqrstuvwxyz', 'abcdefghijklmnopqrstuvwxyz'],
            vec['0123456789', '0123456789'],
        ];
    }

    <<DataProvider('specialCharacterProvider')>>
    public function testTransliterate(string $value, string $expected): void {
        self::assertSame($expected, Str::transliterate($value));
    }

    public function testTransliterateOverrideUnknown(): void {
        self::assertSame('HHH', Str::transliterate('🎂🚧🏆', 'H'));
        self::assertSame('Hello', Str::transliterate('🎂', 'Hello'));
        self::assertSame('', Str::transliterate(''));
    }

    <<DataProvider('specialCharacterProvider')>>
    public function testTransliterateStrict(
        string $value,
        string $expected,
    ): void {
        self::assertSame($expected, Str::transliterate($value, '?', true));
    }

    // The translator is a real Translator with no lines, so the key comes
    // back with its replacements (Laravel's stub also appends the locale).
    public function testTransReturnsStringable(): void {
        \Illuminate\Support\Facades\Lang::swap(
            new \Illuminate\Translation\Translator(
                new \Illuminate\Translation\ArrayLoader(),
                'en',
            ),
        );
        try {
            $string = Str::trans('Hello :name', dict['name' => 'Taylor'], 'en');
            self::assertSame('Hello Taylor', $string->toString());
        } finally {
            \Illuminate\Support\Facades\Facade::clearResolvedInstances();
        }
    }

    public function testSlug(): void {
        self::assertSame('hello-world', Str::slug('hello world'));
        self::assertSame('hello-world', Str::slug('hello-world'));
        self::assertSame('hello-world', Str::slug('hello_world'));
        self::assertSame('hello_world', Str::slug('hello_world', '_'));
        self::assertSame('user-at-host', Str::slug('user@host'));
        self::assertSame(
            'سلام-دنیا',
            Str::slug('سلام دنیا', '-', null),
        );
        self::assertSame('sometext', Str::slug('some text', ''));
        self::assertSame('', Str::slug('', ''));
        self::assertSame('', Str::slug(''));
        self::assertSame(
            'bsm-allah',
            Str::slug('بسم الله', '-', 'en', dict['allh' => 'allah']),
        );
        self::assertSame(
            '500-dollar-bill',
            Str::slug('500$ bill', '-', 'en', dict['$' => 'dollar']),
        );
        self::assertSame(
            '500-dollar-bill',
            Str::slug('500--$----bill', '-', 'en', dict['$' => 'dollar']),
        );
        self::assertSame(
            '500-dollar-bill',
            Str::slug('500-$-bill', '-', 'en', dict['$' => 'dollar']),
        );
        self::assertSame(
            '500-dollar-bill',
            Str::slug('500$--bill', '-', 'en', dict['$' => 'dollar']),
        );
        self::assertSame(
            '500-dollar-bill',
            Str::slug('500-$--bill', '-', 'en', dict['$' => 'dollar']),
        );
        self::assertSame(
            'أحمد-في-المدرسة',
            Str::slug(
                'أحمد@المدرسة',
                '-',
                null,
                dict['@' => 'في'],
            ),
        );
    }

    public function testStrStart(): void {
        self::assertSame('/test/string', Str::start('test/string', '/'));
        self::assertSame('/test/string', Str::start('/test/string', '/'));
        self::assertSame('/test/string', Str::start('//test/string', '/'));
        self::assertSame('test/string', Str::start('test/string', ''));
        self::assertSame('', Str::start('', ''));
    }

    public function testFlushCache(): void {
        $property =
            (new \ReflectionClass(Str::class))->getProperty('snakeCache');
        $property->setAccessible(true);

        Str::flushCache();
        self::assertEmpty($property->getValue());

        Str::snake('Taylor Otwell');
        self::assertNotEmpty($property->getValue());

        Str::flushCache();
        self::assertEmpty($property->getValue());
    }

    public function testFinish(): void {
        self::assertSame('abbc', Str::finish('ab', 'bc'));
        self::assertSame('abbc', Str::finish('abbcbc', 'bc'));
        self::assertSame('abcbbc', Str::finish('abcbbcbc', 'bc'));
        self::assertSame('test/string/', Str::finish('test/string', '/'));
        self::assertSame('test/string/', Str::finish('test/string/', '/'));
        self::assertSame('test/string/', Str::finish('test/string//', '/'));
        self::assertSame('test/string', Str::finish('test/string', ''));
        self::assertSame('', Str::finish('', ''));
    }

    public function testWrap(): void {
        self::assertSame('"value"', Str::wrap('value', '"'));
        self::assertSame('foo-bar-baz', Str::wrap('-bar-', 'foo', 'baz'));
    }

    public function testWrapEdgeCases(): void {
        self::assertSame('[]mid[]', Str::wrap('mid', '[]'));
        self::assertSame('(mid', Str::wrap('mid', '(', ''));
        self::assertSame('<mid<', Str::wrap('mid', '<'));
        self::assertSame('value', Str::wrap('value', ''));
        self::assertSame('[][]', Str::wrap('', '[]'));
        self::assertSame('«値»', Str::wrap('値', '«', '»'));
        self::assertSame('🧪X🧪', Str::wrap('X', '🧪'));
    }

    public function testUnwrap(): void {
        self::assertSame('value', Str::unwrap('"value"', '"'));
        self::assertSame('value', Str::unwrap('"value', '"'));
        self::assertSame('value', Str::unwrap('value"', '"'));
        self::assertSame('bar', Str::unwrap('foo-bar-baz', 'foo-', '-baz'));
        self::assertSame(
            'some: "json"',
            Str::unwrap('{some: "json"}', '{', '}'),
        );
    }

    public function testIs(): void {
        self::assertTrue(Str::is('/', '/'));
        self::assertFalse(Str::is('/', ' /'));
        self::assertFalse(Str::is('/', '/a'));
        self::assertTrue(Str::is('foo/*', 'foo/bar/baz'));

        self::assertTrue(Str::is('*@*', 'App\Class@method'));
        self::assertTrue(Str::is('*@*', 'app\Class@'));
        self::assertTrue(Str::is('*@*', '@method'));

        // is case sensitive
        self::assertFalse(Str::is('*BAZ*', 'foo/bar/baz'));
        self::assertFalse(Str::is('*FOO*', 'foo/bar/baz'));
        self::assertFalse(Str::is('A', 'a'));

        // is not case sensitive
        self::assertTrue(Str::is('A', 'a', true));
        self::assertTrue(Str::is('*BAZ*', 'foo/bar/baz', true));
        self::assertTrue(Str::is(vec['A*', 'B*'], 'a/', true));
        self::assertFalse(Str::is(vec['A*', 'B*'], 'f/', true));
        self::assertTrue(Str::is('FOO', 'foo', true));
        self::assertTrue(Str::is('*FOO*', 'foo/bar/baz', true));
        self::assertTrue(Str::is('foo/*', 'FOO/bar', true));

        // Accepts array of patterns
        self::assertTrue(Str::is(vec['a*', 'b*'], 'a/'));
        self::assertTrue(Str::is(vec['a*', 'b*'], 'b/'));
        self::assertFalse(Str::is(vec['a*', 'b*'], 'f/'));

        // numeric values and patterns
        self::assertFalse(Str::is(vec['a*', 'b*'], '123'));
        self::assertTrue(Str::is(vec['*2*', 'b*'], '11211'));

        self::assertTrue(Str::is('*/foo', 'blah/baz/foo'));

        $valueObject = 'foo/bar/baz';
        $patternObject = 'foo/*';

        self::assertTrue(Str::is('foo/bar/baz', $valueObject));
        self::assertTrue(Str::is($patternObject, $valueObject));

        // empty patterns
        self::assertFalse(Str::is(vec[], 'test'));

        self::assertFalse(Str::is('', '0'));
        self::assertFalse(Str::is(vec[''], '0'));
        self::assertTrue(Str::is(vec[''], ''));
    }

    public function testIsWithMultilineStrings(): void {
        self::assertFalse(Str::is('/', "/\n"));
        self::assertTrue(Str::is('/*', "/\n"));
        self::assertTrue(Str::is('*/*', "/\n"));
        self::assertTrue(Str::is('*/*', "\n/\n"));

        self::assertTrue(Str::is('*', "\n"));
        self::assertTrue(Str::is('*', "\n\n"));
        self::assertFalse(Str::is('', "\n"));
        self::assertFalse(Str::is('', "\n\n"));

        $multilineValue =
            "<?php\n\nnamespace Illuminate\\Tests\\Support;\n\nuse Exception;";

        self::assertTrue(Str::is($multilineValue, $multilineValue));
        self::assertTrue(Str::is('*', $multilineValue));
        self::assertTrue(
            Str::is('*namespace Illuminate\Tests\*', $multilineValue),
        );
        self::assertFalse(
            Str::is('namespace Illuminate\Tests\*', $multilineValue),
        );
        self::assertFalse(
            Str::is('*namespace Illuminate\Tests', $multilineValue),
        );
        self::assertTrue(Str::is('<?php*', $multilineValue));
        self::assertTrue(
            Str::is('<?php*namespace Illuminate\Tests\*', $multilineValue),
        );
        self::assertFalse(Str::is('use Exception;', $multilineValue));
        self::assertFalse(Str::is('use Exception;*', $multilineValue));
        self::assertTrue(Str::is('*use Exception;', $multilineValue));

        self::assertTrue(
            Str::is("<?php\n\nnamespace Illuminate\\Tests\\*", $multilineValue),
        );

        self::assertTrue(
            Str::is(
                "<?php\n*\nnamespace Illuminate\\Tests\\*",
                $multilineValue,
            ),
        );

        self::assertTrue(
            Str::is("<?php\n\nnamespace Illuminate\\Tests\\*", $multilineValue),
        );
    }

    public function testIsUrl(): void {
        self::assertTrue(Str::isUrl('https://laravel.com'));
        self::assertTrue(Str::isUrl('http://localhost'));
        self::assertTrue(Str::isUrl('http://l'));
        self::assertTrue(Str::isUrl('http://l:8000'));
        self::assertTrue(Str::isUrl('http://l:8000/path'));
        self::assertTrue(Str::isUrl('http://a.b'));
        self::assertTrue(Str::isUrl('http://sub.domain.com'));
        self::assertTrue(Str::isUrl('http://my-site.com'));
        self::assertTrue(Str::isUrl('https://example.com:8080/path?q=1#frag'));
        self::assertTrue(Str::isUrl('https://xn--e1afmkfd.xn--p1ai'));
        self::assertTrue(
            Str::isUrl('https://xn--e1afmkfd.xn--e1afmkfd.xn--p1ai'),
        );
        self::assertTrue(Str::isUrl('https://1.xn--e1afmkfd.xn--p1ai'));
        self::assertFalse(Str::isUrl('invalid url'));
        self::assertFalse(Str::isUrl('http://.'));
        self::assertFalse(Str::isUrl('http://...'));
        self::assertFalse(Str::isUrl('http:///path'));
    }

    <<DataProvider('validUuidList')>>
    public function testIsUuidWithValidUuid(string $uuid): void {
        self::assertTrue(Str::isUuid($uuid));
    }

    <<DataProvider('invalidUuidList')>>
    public function testIsUuidWithInvalidUuid(string $uuid): void {
        self::assertFalse(Str::isUuid($uuid));
    }

    <<DataProvider('uuidVersionList')>>
    public function testIsUuidWithVersion(
        string $uuid,
        ?arraykey $version,
        bool $passes,
    ): void {
        self::assertSame(Str::isUuid($uuid, $version), $passes);
    }

    public function testIsUlid(): void {
        self::assertTrue(Str::isUlid('01ARZ3NDEKTSV4RRFFQ69G5FAV'));

        self::assertFalse(Str::isUlid('not-a-ulid'));
        self::assertFalse(Str::isUlid('01ARZ3NDEKTSV4RRFFQ69G5FA'));
        self::assertFalse(Str::isUlid(null));
        self::assertFalse(Str::isUlid(vec['not', 'a', 'ulid']));
    }

    public function testIsJson(): void {
        self::assertTrue(Str::isJson('1'));
        self::assertTrue(Str::isJson('[1,2,3]'));
        self::assertTrue(Str::isJson('[1,   2,   3]'));
        self::assertTrue(Str::isJson('{"first": "John", "last": "Doe"}'));
        self::assertTrue(Str::isJson(
            '[{"first": "John", "last": "Doe"}, {"first": "Jane", "last": "Doe"}]',
        ));

        self::assertFalse(Str::isJson('1,'));
        self::assertFalse(Str::isJson('[1,2,3'));
        self::assertFalse(Str::isJson('[1,   2   3]'));
        self::assertFalse(Str::isJson('{first: "John"}'));
        self::assertFalse(Str::isJson('[{first: "John"}, {first: "Jane"}]'));
        self::assertFalse(Str::isJson(''));
        self::assertFalse(Str::isJson(null));
        self::assertFalse(Str::isJson(vec[]));
    }

    public function testIsMatch(): void {
        self::assertTrue(Str::isMatch('/.*,.*!/', 'Hello, Laravel!'));
        self::assertTrue(Str::isMatch('/^.*$(.*)/', 'Hello, Laravel!'));
        self::assertTrue(Str::isMatch('/laravel/i', 'Hello, Laravel!'));
        self::assertTrue(Str::isMatch('/^(.*(.*(.*)))/', 'Hello, Laravel!'));

        self::assertFalse(Str::isMatch('/H.o/', 'Hello, Laravel!'));
        self::assertFalse(Str::isMatch('/^laravel!/i', 'Hello, Laravel!'));
        self::assertFalse(Str::isMatch('/laravel!(.*)/', 'Hello, Laravel!'));
        self::assertFalse(Str::isMatch('/^[a-zA-Z,!]+$/', 'Hello, Laravel!'));

        self::assertTrue(
            Str::isMatch(vec['/.*,.*!/', '/H.o/'], 'Hello, Laravel!'),
        );
        self::assertTrue(
            Str::isMatch(vec['/^laravel!/i', '/^.*$(.*)/'], 'Hello, Laravel!'),
        );
        self::assertTrue(
            Str::isMatch(
                vec['/laravel/i', '/laravel!(.*)/'],
                'Hello, Laravel!',
            ),
        );
        self::assertTrue(Str::isMatch(
            vec['/^[a-zA-Z,!]+$/', '/^(.*(.*(.*)))/'],
            'Hello, Laravel!',
        ));
    }

    public function testKebab(): void {
        self::assertSame(
            'laravel-php-framework',
            Str::kebab('LaravelPhpFramework'),
        );
        self::assertSame(
            'laravel-php-framework',
            Str::kebab('Laravel Php Framework'),
        );
        self::assertSame(
            'laravel❤-php-framework',
            Str::kebab('Laravel ❤ Php Framework'),
        );
        self::assertSame('', Str::kebab(''));
    }

    public function testLower(): void {
        self::assertSame('foo bar baz', Str::lower('FOO BAR BAZ'));
        self::assertSame('foo bar baz', Str::lower('fOo Bar bAz'));
    }

    public function testUpper(): void {
        self::assertSame('FOO BAR BAZ', Str::upper('foo bar baz'));
        self::assertSame('FOO BAR BAZ', Str::upper('foO bAr BaZ'));
    }

    public function testLimit(): void {
        self::assertSame(
            'Laravel is...',
            Str::limit(
                'Laravel is a free, open source PHP web application framework.',
                10,
            ),
        );
        self::assertSame('这是一...', Str::limit('这是一段中文', 6));
        self::assertSame(
            'Laravel is a...',
            Str::limit(
                'Laravel is a free, open source PHP web application framework.',
                15,
                '...',
                true,
            ),
        );

        $string = 'The PHP framework for web artisans.';
        self::assertSame('The PHP...', Str::limit($string, 7));
        self::assertSame('The PHP...', Str::limit($string, 10, '...', true));
        self::assertSame('The PHP', Str::limit($string, 7, ''));
        self::assertSame('The PHP', Str::limit($string, 10, '', true));
        self::assertSame(
            'The PHP framework for web artisans.',
            Str::limit($string, 100),
        );
        self::assertSame(
            'The PHP framework for web artisans.',
            Str::limit($string, 100, '...', true),
        );
        self::assertSame(
            'The PHP framework...',
            Str::limit($string, 20, '...', true),
        );

        $nonAsciiString = '这是一段中文';
        self::assertSame('这是一...', Str::limit($nonAsciiString, 6));
        self::assertSame(
            '这是一...',
            Str::limit($nonAsciiString, 6, '...', true),
        );
        self::assertSame('这是一', Str::limit($nonAsciiString, 6, ''));
        self::assertSame('这是一', Str::limit($nonAsciiString, 6, '', true));
    }

    public function testLength(): void {
        self::assertEquals(11, Str::length('foo bar baz'));
        self::assertEquals(11, Str::length('foo bar baz', 'UTF-8'));
    }

    public function testNumbers(): void {
        self::assertSame('5551234567', Str::numbers('(555) 123-4567'));
        self::assertSame('443', Str::numbers('L4r4v3l!'));
        self::assertSame('', Str::numbers('Laravel!'));

        $arrayValue = vec['(555) 123-4567', 'L4r4v3l', 'Laravel!'];
        $arrayExpected = vec['5551234567', '443', ''];
        self::assertSame($arrayExpected, Str::numbers($arrayValue));
    }

    public function testRandom(): void {
        self::assertEquals(16, Str\length(Str::random()));
        $randomInteger = \random_int(1, 100);
        self::assertEquals(
            $randomInteger,
            Str\length(Str::random($randomInteger)),
        );
    }

    public function testWhetherTheNumberOfGeneratedCharactersIsEquallyDistributed(
    ): void {
        $results = dict[];

        // take 620.000 samples, because there are 62 different characters
        for ($i = 0; $i < 620000; $i++) {
            $random = Str::random(1);
            $results[$random] = ($results[$random] ?? 0) + 1;
        }

        // Each character should occur close to 10_000 times. The expected
        // count is binomially distributed with a standard deviation of
        // ~100, so allow a generous margin to avoid flaky failures from
        // ordinary sampling noise.
        foreach ($results as $result) {
            self::assertEqualsWithDelta(10000, $result, 800);
        }
    }

    public function testRandomStringFactoryCanBeSet(): void {
        Str::createRandomStringsUsing($length ==> 'length:'.(string)$length);

        self::assertSame('length:7', Str::random(7));
        self::assertSame('length:7', Str::random(7));

        Str::createRandomStringsNormally();

        self::assertNotSame('length:7', Str::random());
    }

    public function testItCanSpecifyASequenceOfRandomStringsToUtilise(): void {
        Str::createRandomStringsUsingSequence(dict[
            0 => 'x',
            // 1 => just generate a random one here...
            2 => 'y',
            3 => 'z',
            // ... => continue to generate random strings...
        ]);

        self::assertSame('x', Str::random());
        self::assertSame(16, \mb_strlen(Str::random()));
        self::assertSame('y', Str::random());
        self::assertSame('z', Str::random());
        self::assertSame(16, \mb_strlen(Str::random()));
        self::assertSame(16, \mb_strlen(Str::random()));

        Str::createRandomStringsNormally();
    }

    public function testItCanSpecifyAFallbackForARandomStringSequence(): void {
        Str::createRandomStringsUsingSequence(
            vec[Str::random(), Str::random()],
            (int $_): string ==> {
                throw new \Exception('Out of random strings.');
            },
        );
        Str::random();
        Str::random();

        try {
            self::assertThrows(
                \Exception::class,
                () ==> Str::random(),
                'Out of random strings.',
            );
        } finally {
            Str::createRandomStringsNormally();
        }
    }

    public function testReplace(): void {
        self::assertSame(
            'foo bar laravel',
            Str::replace('baz', 'laravel', 'foo bar baz'),
        );
        self::assertSame(
            'foo bar laravel',
            Str::replace('baz', 'laravel', 'foo bar Baz', false),
        );
        self::assertSame(
            'foo bar baz 8.x',
            Str::replace('?', '8.x', 'foo bar baz ?'),
        );
        self::assertSame(
            'foo bar baz 8.x',
            Str::replace('x', '8.x', 'foo bar baz X', false),
        );
        self::assertSame('foo/bar/baz', Str::replace(' ', '/', 'foo bar baz'));
        self::assertSame(
            'foo bar baz',
            Str::replace(
                vec['?1', '?2', '?3'],
                vec['foo', 'bar', 'baz'],
                '?1 ?2 ?3',
            ),
        );
        self::assertSame(
            vec['foo', 'bar', 'baz'],
            Str::replace(
                new Collection(vec['?1', '?2', '?3']),
                new Collection(vec['foo', 'bar', 'baz']),
                new Collection(vec['?1', '?2', '?3']),
            ),
        );

        self::assertSame(
            'Xltý kôň',
            Str::replace('ž', 'X', 'Žltý kôň', false),
        );
        self::assertSame(
            'žltý pes',
            Str::replace('KÔŇ', 'pes', 'žltý kôň', false),
        );
        self::assertSame(
            'Xltý pes',
            Str::replace(
                vec['ž', 'KÔŇ'],
                vec['X', 'pes'],
                'Žltý kôň',
                false,
            ),
        );
        self::assertSame(
            vec['Xltý', 'kôň'],
            Str::replace('ž', 'X', vec['Žltý', 'kôň'], false),
        );
        self::assertSame(
            'ſ Yito X',
            Str::replace(vec['s', 'ž'], vec['X', 'Y'], 'ſ žito s', false),
        );
        self::assertSame(
            "caf\xC3 X",
            Str::replace('ž', 'X', "caf\xC3 ž", false),
        );
    }

    public function testReplaceThrowsForScalarSearchAndArrayReplacement(
    ): void {
        self::assertThrows(
            \TypeError::class,
            () ==> Str::replace('ž', vec['X'], 'Ž', false),
        );
    }

    public function testReplaceArray(): void {
        self::assertSame(
            'foo/bar/baz',
            Str::replaceArray('?', vec['foo', 'bar', 'baz'], '?/?/?'),
        );
        self::assertSame(
            'foo/bar/baz/?',
            Str::replaceArray('?', vec['foo', 'bar', 'baz'], '?/?/?/?'),
        );
        self::assertSame(
            'foo/bar',
            Str::replaceArray('?', vec['foo', 'bar', 'baz'], '?/?'),
        );
        self::assertSame(
            '?/?/?',
            Str::replaceArray('x', vec['foo', 'bar', 'baz'], '?/?/?'),
        );
        // Ensure recursive replacements are avoided
        self::assertSame(
            'foo?/bar/baz',
            Str::replaceArray('?', vec['foo?', 'bar', 'baz'], '?/?/?'),
        );
        // Test for associative array support
        self::assertSame(
            'foo/bar',
            Str::replaceArray('?', dict[1 => 'foo', 2 => 'bar'], '?/?'),
        );
        self::assertSame(
            'foo/bar',
            Str::replaceArray('?', dict['x' => 'foo', 'y' => 'bar'], '?/?'),
        );
    }

    public function testReplaceFirst(): void {
        self::assertSame(
            'fooqux foobar',
            Str::replaceFirst('bar', 'qux', 'foobar foobar'),
        );
        self::assertSame(
            'foo/qux? foo/bar?',
            Str::replaceFirst('bar?', 'qux?', 'foo/bar? foo/bar?'),
        );
        self::assertSame(
            'foo foobar',
            Str::replaceFirst('bar', '', 'foobar foobar'),
        );
        self::assertSame(
            'foobar foobar',
            Str::replaceFirst('xxx', 'yyy', 'foobar foobar'),
        );
        self::assertSame(
            'foobar foobar',
            Str::replaceFirst('', 'yyy', 'foobar foobar'),
        );
        self::assertSame('1', Str::replaceFirst('0', '1', '0'));
        // Test for multibyte string support
        self::assertSame(
            'Jxxxnköping Malmö',
            Str::replaceFirst('ö', 'xxx', 'Jönköping Malmö'),
        );
        self::assertSame(
            'Jönköping Malmö',
            Str::replaceFirst('', 'yyy', 'Jönköping Malmö'),
        );
    }

    public function testReplaceStart(): void {
        self::assertSame(
            'foobar foobar',
            Str::replaceStart('bar', 'qux', 'foobar foobar'),
        );
        self::assertSame(
            'foo/bar? foo/bar?',
            Str::replaceStart('bar?', 'qux?', 'foo/bar? foo/bar?'),
        );
        self::assertSame(
            'quxbar foobar',
            Str::replaceStart('foo', 'qux', 'foobar foobar'),
        );
        self::assertSame(
            'qux? foo/bar?',
            Str::replaceStart('foo/bar?', 'qux?', 'foo/bar? foo/bar?'),
        );
        self::assertSame(
            'bar foobar',
            Str::replaceStart('foo', '', 'foobar foobar'),
        );
        self::assertSame('1', Str::replaceStart('0', '1', '0'));
        // Test for multibyte string support
        self::assertSame(
            'xxxnköping Malmö',
            Str::replaceStart('Jö', 'xxx', 'Jönköping Malmö'),
        );
        self::assertSame(
            'Jönköping Malmö',
            Str::replaceStart('', 'yyy', 'Jönköping Malmö'),
        );
    }

    public function testReplaceLast(): void {
        self::assertSame(
            'foobar fooqux',
            Str::replaceLast('bar', 'qux', 'foobar foobar'),
        );
        self::assertSame(
            'foo/bar? foo/qux?',
            Str::replaceLast('bar?', 'qux?', 'foo/bar? foo/bar?'),
        );
        self::assertSame(
            'foobar foo',
            Str::replaceLast('bar', '', 'foobar foobar'),
        );
        self::assertSame(
            'foobar foobar',
            Str::replaceLast('xxx', 'yyy', 'foobar foobar'),
        );
        self::assertSame(
            'foobar foobar',
            Str::replaceLast('', 'yyy', 'foobar foobar'),
        );
        // Test for multibyte string support
        self::assertSame(
            'Malmö Jönkxxxping',
            Str::replaceLast('ö', 'xxx', 'Malmö Jönköping'),
        );
        self::assertSame(
            'Malmö Jönköping',
            Str::replaceLast('', 'yyy', 'Malmö Jönköping'),
        );
    }

    public function testReplaceEnd(): void {
        self::assertSame(
            'foobar fooqux',
            Str::replaceEnd('bar', 'qux', 'foobar foobar'),
        );
        self::assertSame(
            'foo/bar? foo/qux?',
            Str::replaceEnd('bar?', 'qux?', 'foo/bar? foo/bar?'),
        );
        self::assertSame(
            'foobar foo',
            Str::replaceEnd('bar', '', 'foobar foobar'),
        );
        self::assertSame(
            'foobar foobar',
            Str::replaceEnd('xxx', 'yyy', 'foobar foobar'),
        );
        self::assertSame(
            'foobar foobar',
            Str::replaceEnd('', 'yyy', 'foobar foobar'),
        );
        self::assertSame(
            'fooxxx foobar',
            Str::replaceEnd('xxx', 'yyy', 'fooxxx foobar'),
        );

        // // Test for multibyte string support
        self::assertSame(
            'Malmö Jönköping',
            Str::replaceEnd('ö', 'xxx', 'Malmö Jönköping'),
        );
        self::assertSame(
            'Malmö Jönkyyy',
            Str::replaceEnd('öping', 'yyy', 'Malmö Jönköping'),
        );
    }

    public function testRemove(): void {
        self::assertSame('Fbar', Str::remove('o', 'Foobar'));
        self::assertSame('Foo', Str::remove('bar', 'Foobar'));
        self::assertSame('oobar', Str::remove('F', 'Foobar'));
        self::assertSame('Foobar', Str::remove('f', 'Foobar'));
        self::assertSame('oobar', Str::remove('f', 'Foobar', false));

        self::assertSame('Fbr', Str::remove(vec['o', 'a'], 'Foobar'));
        self::assertSame('Fooar', Str::remove(vec['f', 'b'], 'Foobar'));
        self::assertSame('ooar', Str::remove(vec['f', 'b'], 'Foobar', false));
        self::assertSame('Foobar', Str::remove(vec['f', '|'], 'Foo|bar'));

        self::assertSame('ltý', Str::remove('ž', 'Žltý', false));
        self::assertSame(
            'žltý ',
            Str::remove('KÔŇ', 'žltý kôň', false),
        );

        self::assertSame(
            vec['Fbar', 'Bar'],
            Str::remove('o', vec['Foobar', 'Boar']),
        );
        self::assertSame(
            vec['Fbar', 'Bar'],
            Str::remove('o', new Collection(vec['Foobar', 'Boar'])),
        );
        self::assertSame(
            vec['Fbr', 'Br'],
            Str::remove(
                new Collection(vec['o', 'a']),
                new Collection(vec['Foobar', 'Boar']),
            ),
        );
        self::assertSame(
            vec['Fooar', 'oar'],
            Str::remove('b', new Collection(vec['Foobar', 'Boar']), false),
        );
        self::assertSame(
            vec['ltý', 'ito'],
            Str::remove('ž', new Collection(vec['Žltý', 'žito']), false),
        );
    }

    public function testReverse(): void {
        self::assertSame('FooBar', Str::reverse('raBooF'));
        self::assertSame('Teniszütő', Str::reverse('őtüzsineT'));
        self::assertSame('❤MultiByte☆', Str::reverse('☆etyBitluM❤'));
    }

    public function testSnake(): void {
        self::assertSame(
            'laravel_p_h_p_framework',
            Str::snake('LaravelPHPFramework'),
        );
        self::assertSame(
            'laravel_php_framework',
            Str::snake('LaravelPhpFramework'),
        );
        self::assertSame(
            'laravel php framework',
            Str::snake('LaravelPhpFramework', ' '),
        );
        self::assertSame(
            'laravel_php_framework',
            Str::snake('Laravel Php Framework'),
        );
        self::assertSame(
            'laravel_php_framework',
            Str::snake('Laravel    Php      Framework   '),
        );
        // ensure cache keys don't overlap
        self::assertSame(
            'laravel__php__framework',
            Str::snake('LaravelPhpFramework', '__'),
        );
        self::assertSame(
            'laravel_php_framework_',
            Str::snake('LaravelPhpFramework_', '_'),
        );
        self::assertSame(
            'laravel_php_framework',
            Str::snake('laravel php Framework'),
        );
        self::assertSame(
            'laravel_php_frame_work',
            Str::snake('laravel php FrameWork'),
        );
        // prevent breaking changes
        self::assertSame('foo-bar', Str::snake('foo-bar'));
        self::assertSame('foo-_bar', Str::snake('Foo-Bar'));
        self::assertSame('foo__bar', Str::snake('Foo_Bar'));
        self::assertSame('żółtałódka', Str::snake('ŻółtaŁódka'));
    }

    public function testTrim(): void {
        self::assertSame('foo bar', Str::trim('   foo bar   '));
        self::assertSame('foo bar', Str::trim('foo bar   '));
        self::assertSame('foo bar', Str::trim('   foo bar'));
        self::assertSame('foo bar', Str::trim('foo bar'));
        self::assertSame(' foo bar ', Str::trim(' foo bar ', ''));
        self::assertSame('foo bar', Str::trim(' foo bar ', ' '));
        self::assertSame('foo  bar', Str::trim('-foo  bar_', '-_'));

        self::assertSame('foo    bar', Str::trim(' foo    bar '));

        self::assertSame('123', Str::trim('   123    '));
        self::assertSame('だ', Str::trim('だ'));
        self::assertSame('ム', Str::trim('ム'));
        self::assertSame('だ', Str::trim('   だ    '));
        self::assertSame('ム', Str::trim('   ム    '));

        self::assertSame(
            'foo bar',
            Str::trim("\n                foo bar\n            "),
        );
        self::assertSame(
            "foo\n                bar",
            Str::trim(
                "\n                foo\n                bar\n            ",
            ),
        );

        self::assertSame("\xE9", Str::trim(" \xE9 "));

        $trimDefaultChars = vec[' ', "\n", "\r", "\t", "\v", "\0"];

        foreach ($trimDefaultChars as $char) {
            self::assertSame('', Str::trim(" {$char} "));
            self::assertSame(Str\trim(" {$char} "), Str::trim(" {$char} "));

            self::assertSame('foo bar', Str::trim("{$char} foo bar {$char}"));
            self::assertSame(
                Str\trim("{$char} foo bar {$char}"),
                Str::trim("{$char} foo bar {$char}"),
            );
        }
    }

    public function testLtrim(): void {
        self::assertSame('foo    bar ', Str::ltrim(' foo    bar '));

        self::assertSame('123    ', Str::ltrim('   123    '));
        self::assertSame('だ', Str::ltrim('だ'));
        self::assertSame('ム', Str::ltrim('ム'));
        self::assertSame('だ    ', Str::ltrim('   だ    '));
        self::assertSame('ム    ', Str::ltrim('   ム    '));

        self::assertSame(
            "foo bar\n            ",
            Str::ltrim("\n                foo bar\n            "),
        );
        self::assertSame("\xE9 ", Str::ltrim(" \xE9 "));

        $ltrimDefaultChars = vec[' ', "\n", "\r", "\t", "\v", "\0"];

        foreach ($ltrimDefaultChars as $char) {
            self::assertSame('', Str::ltrim(" {$char} "));
            self::assertSame(
                Str\trim_left(" {$char} "),
                Str::ltrim(" {$char} "),
            );

            self::assertSame(
                "foo bar {$char}",
                Str::ltrim("{$char} foo bar {$char}"),
            );
            self::assertSame(
                Str\trim_left("{$char} foo bar {$char}"),
                Str::ltrim("{$char} foo bar {$char}"),
            );
        }
    }

    public function testRtrim(): void {
        self::assertSame(' foo    bar', Str::rtrim(' foo    bar '));

        self::assertSame('   123', Str::rtrim('   123    '));
        self::assertSame('だ', Str::rtrim('だ'));
        self::assertSame('ム', Str::rtrim('ム'));
        self::assertSame('   だ', Str::rtrim('   だ    '));
        self::assertSame('   ム', Str::rtrim('   ム    '));

        self::assertSame(
            "\n                foo bar",
            Str::rtrim("\n                foo bar\n            "),
        );

        self::assertSame(" \xE9", Str::rtrim(" \xE9 "));

        $rtrimDefaultChars = vec[' ', "\n", "\r", "\t", "\v", "\0"];

        foreach ($rtrimDefaultChars as $char) {
            self::assertSame('', Str::rtrim(" {$char} "));
            self::assertSame(
                Str\trim_right(" {$char} "),
                Str::rtrim(" {$char} "),
            );

            self::assertSame(
                "{$char} foo bar",
                Str::rtrim("{$char} foo bar {$char}"),
            );
            self::assertSame(
                Str\trim_right("{$char} foo bar {$char}"),
                Str::rtrim("{$char} foo bar {$char}"),
            );
        }
    }

    public function testTrimAndRtrimHandleLongInteriorWhitespaceRuns(): void {
        $run = Str\repeat(" \u{200B}\t", 20000);

        self::assertSame("[{$run}x", Str::trim("{$run}[{$run}x{$run}"));
        self::assertSame("{$run}[{$run}x", Str::rtrim("{$run}[{$run}x{$run}"));
        self::assertSame('', Str::trim($run));
        self::assertSame('', Str::rtrim($run));
        self::assertSame('a b c', Str::trim(" a b c\u{00A0}\u{FEFF}\n"));
        self::assertSame(' a  b', Str::rtrim(" a  b \u{3000}\r\n"));
    }

    public function testSquish(): void {
        self::assertSame(
            'laravel php framework',
            Str::squish(' laravel   php  framework '),
        );
        self::assertSame(
            'laravel php framework',
            Str::squish("laravel\t\tphp\n\nframework"),
        );
        self::assertSame(
            'laravel php framework',
            Str::squish(
                "\n            laravel\n            php\n            framework\n        ",
            ),
        );
        self::assertSame(
            'laravel php framework',
            Str::squish('   laravel   php   framework   '),
        );
        self::assertSame('123', Str::squish('   123    '));
        self::assertSame('だ', Str::squish('だ'));
        self::assertSame('ム', Str::squish('ム'));
        self::assertSame('だ', Str::squish('   だ    '));
        self::assertSame('ム', Str::squish('   ム    '));
        self::assertSame(
            'laravel php framework',
            Str::squish('laravelㅤㅤㅤphpㅤframework'),
        );
        self::assertSame(
            'laravel php framework',
            Str::squish(
                'laravelᅠᅠᅠᅠᅠᅠᅠᅠᅠᅠphpᅠᅠframework',
            ),
        );
    }

    public function testStudly(): void {
        self::assertSame(
            'LaravelPHPFramework',
            Str::studly('laravel_p_h_p_framework'),
        );
        self::assertSame(
            'LaravelPhpFramework',
            Str::studly('laravel_php_framework'),
        );
        self::assertSame(
            'LaravelPhPFramework',
            Str::studly('laravel-phP-framework'),
        );
        self::assertSame(
            'LaravelPhpFramework',
            Str::studly('laravel  -_-  php   -_-   framework   '),
        );

        self::assertSame('FooBar', Str::studly('fooBar'));
        self::assertSame('FooBar', Str::studly('foo_bar'));
        self::assertSame('FooBar', Str::studly('foo_bar')); // test cache
        self::assertSame('FooBarBaz', Str::studly('foo-barBaz'));
        self::assertSame('FooBarBaz', Str::studly('foo-bar_baz'));

        self::assertSame(
            'ÖffentlicheÜberraschungen',
            Str::studly('öffentliche-überraschungen'),
        );
        self::assertSame('❤MultiByte☆', Str::studly('❤ multi-byte☆'));

        self::assertSame('LaravelRocks!', Str::studly('laravel rocks!'));

        // normalize: true — all-uppercase words (acronyms) are treated as
        // single words
        self::assertSame('Cbor', Str::studly('CBOR', true));
        self::assertSame('Fmls', Str::studly('FMLS', true));
        self::assertSame('AllCaps', Str::studly('ALL_CAPS', true));
        self::assertSame('AllJersey', Str::studly('AllJersey', true));
        self::assertSame('AllJersey', Str::studly('all_jersey', true));
        self::assertSame('FooBar', Str::studly('foo_bar', true));
    }

    public function testPascal(): void {
        self::assertSame(
            'LaravelPhpFramework',
            Str::pascal('laravel_php_framework'),
        );
        self::assertSame(
            'LaravelPhpFramework',
            Str::pascal('laravel-php-framework'),
        );
        self::assertSame(
            'LaravelPhpFramework',
            Str::pascal('laravel  -_-  php   -_-   framework   '),
        );

        self::assertSame('FooBar', Str::pascal('fooBar'));
        self::assertSame('FooBar', Str::pascal('foo_bar'));
        self::assertSame('FooBar', Str::pascal('foo_bar')); // test cache
        self::assertSame('FooBarBaz', Str::pascal('foo-barBaz'));
        self::assertSame('FooBarBaz', Str::pascal('foo-bar_baz'));

        self::assertSame(
            'ÖffentlicheÜberraschungen',
            Str::pascal('öffentliche-überraschungen'),
        );
    }

    public function testMask(): void {
        self::assertSame(
            'tay*************',
            Str::mask('taylor@email.com', '*', 3),
        );
        self::assertSame(
            '******@email.com',
            Str::mask('taylor@email.com', '*', 0, 6),
        );
        self::assertSame(
            'tay*************',
            Str::mask('taylor@email.com', '*', -13),
        );
        self::assertSame(
            'tay***@email.com',
            Str::mask('taylor@email.com', '*', -13, 3),
        );

        self::assertSame(
            '****************',
            Str::mask('taylor@email.com', '*', -17),
        );
        self::assertSame(
            '*****r@email.com',
            Str::mask('taylor@email.com', '*', -99, 5),
        );

        self::assertSame(
            'taylor@email.com',
            Str::mask('taylor@email.com', '*', 16),
        );
        self::assertSame(
            'taylor@email.com',
            Str::mask('taylor@email.com', '*', 16, 99),
        );

        self::assertSame(
            'taylor@email.com',
            Str::mask('taylor@email.com', '', 3),
        );

        self::assertSame(
            'taysssssssssssss',
            Str::mask('taylor@email.com', 'something', 3),
        );
        self::assertSame(
            'taysssssssssssss',
            Str::mask('taylor@email.com', 'something', 3),
        );

        self::assertSame(
            '这是一***',
            Str::mask('这是一段中文', '*', 3),
        );
        self::assertSame(
            '**一段中文',
            Str::mask('这是一段中文', '*', 0, 2),
        );

        self::assertSame(
            'ma*n@email.com',
            Str::mask('maan@email.com', '*', 2, 1),
        );
        self::assertSame(
            'ma***email.com',
            Str::mask('maan@email.com', '*', 2, 3),
        );
        self::assertSame('ma************', Str::mask('maan@email.com', '*', 2));

        self::assertSame(
            'mari*@email.com',
            Str::mask('maria@email.com', '*', 4, 1),
        );
        self::assertSame(
            'tamar*@email.com',
            Str::mask('tamara@email.com', '*', 5, 1),
        );

        self::assertSame(
            '*aria@email.com',
            Str::mask('maria@email.com', '*', 0, 1),
        );
        self::assertSame(
            'maria@email.co*',
            Str::mask('maria@email.com', '*', -1, 1),
        );
        self::assertSame(
            'maria@email.co*',
            Str::mask('maria@email.com', '*', -1),
        );
        self::assertSame(
            '***************',
            Str::mask('maria@email.com', '*', -15),
        );
        self::assertSame(
            '***************',
            Str::mask('maria@email.com', '*', 0),
        );

        // the trailing portion of the string must respect a non-default
        // encoding
        $latin1 = (string)\mb_convert_encoding(
            'José Pérez García',
            'ISO-8859-1',
            'UTF-8',
        );
        $expected = (string)\mb_convert_encoding(
            'José ***** García',
            'ISO-8859-1',
            'UTF-8',
        );
        self::assertSame(
            $expected,
            Str::mask($latin1, '*', 5, 5, 'ISO-8859-1'),
        );
        self::assertSame(
            $expected,
            Str::mask($latin1, '*', -12, 5, 'ISO-8859-1'),
        );
    }

    public function testMatch(): void {
        self::assertSame('bar', Str::match('/bar/', 'foo bar'));
        self::assertSame('bar', Str::match('/foo (.*)/', 'foo bar'));
        self::assertEmpty(Str::match('/nothing/', 'foo bar'));

        self::assertEquals(
            vec['bar', 'bar'],
            vec(Str::matchAll('/bar/', 'bar foo bar')->all()),
        );

        self::assertEquals(
            vec['un', 'ly'],
            vec(Str::matchAll('/f(\w*)/', 'bar fun bar fly')->all()),
        );
        self::assertEmpty(Str::matchAll('/nothing/', 'bar fun bar fly'));

        self::assertEmpty(Str::match('/pattern/', ''));
        self::assertEmpty(Str::matchAll('/pattern/', ''));
    }

    public function testCamel(): void {
        self::assertSame(
            'laravelPHPFramework',
            Str::camel('Laravel_p_h_p_framework'),
        );
        self::assertSame(
            'laravelPhpFramework',
            Str::camel('Laravel_php_framework'),
        );
        self::assertSame(
            'laravelPhPFramework',
            Str::camel('Laravel-phP-framework'),
        );
        self::assertSame(
            'laravelPhpFramework',
            Str::camel('Laravel  -_-  php   -_-   framework   '),
        );

        self::assertSame('fooBar', Str::camel('FooBar'));
        self::assertSame('fooBar', Str::camel('foo_bar'));
        self::assertSame('fooBar', Str::camel('foo_bar')); // test cache
        self::assertSame('fooBarBaz', Str::camel('Foo-barBaz'));
        self::assertSame('fooBarBaz', Str::camel('foo-bar_baz'));

        self::assertSame('', Str::camel(''));
        self::assertSame(
            'lARAVELPHPFRAMEWORK',
            Str::camel('LARAVEL_PHP_FRAMEWORK'),
        );
        self::assertSame(
            'laravelPhpFramework',
            Str::camel('   laravel   php   framework   '),
        );

        self::assertSame('foo1Bar', Str::camel('foo1_bar'));
        self::assertSame('1FooBar', Str::camel('1 foo bar'));

        self::assertSame('überUns', Str::camel('Über uns'));
        self::assertSame('émileZola', Str::camel('émile_zola'));
        self::assertSame('élanVital', Str::camel('Élan-vital'));
    }

    public function testCharAt(): void {
        self::assertSame('р', Str::charAt('Привет, мир!', 1));
        self::assertSame('ち', Str::charAt('「こんにちは世界」', 4));
        self::assertSame('w', Str::charAt('Привет, world!', 8));
        self::assertSame('界', Str::charAt('「こんにちは世界」', -2));
        self::assertNull(Str::charAt('「こんにちは世界」', -200));
        self::assertNull(Str::charAt('Привет, мир!', 100));
    }

    public function testSubstr(): void {
        self::assertSame('Ё', Str::substr('БГДЖИЛЁ', -1));
        self::assertSame('ЛЁ', Str::substr('БГДЖИЛЁ', -2));
        self::assertSame('И', Str::substr('БГДЖИЛЁ', -3, 1));
        self::assertSame('ДЖИЛ', Str::substr('БГДЖИЛЁ', 2, -1));
        self::assertEmpty(Str::substr('БГДЖИЛЁ', 4, -4));
        self::assertSame('ИЛ', Str::substr('БГДЖИЛЁ', -3, -1));
        self::assertSame('ГДЖИЛЁ', Str::substr('БГДЖИЛЁ', 1));
        self::assertSame('ГДЖ', Str::substr('БГДЖИЛЁ', 1, 3));
        self::assertSame('БГДЖ', Str::substr('БГДЖИЛЁ', 0, 4));
        self::assertSame('Ё', Str::substr('БГДЖИЛЁ', -1, 1));
        self::assertEmpty(Str::substr('Б', 2));
    }

    public function testSubstrCount(): void {
        self::assertSame(3, Str::substrCount('laravelPHPFramework', 'a'));
        self::assertSame(0, Str::substrCount('laravelPHPFramework', 'z'));
        self::assertSame(1, Str::substrCount('laravelPHPFramework', 'l', 2));
        self::assertSame(0, Str::substrCount('laravelPHPFramework', 'z', 2));
        self::assertSame(1, Str::substrCount('laravelPHPFramework', 'k', -1));
        self::assertSame(1, Str::substrCount('laravelPHPFramework', 'k', -1));
        self::assertSame(1, Str::substrCount('laravelPHPFramework', 'a', 1, 2));
        self::assertSame(1, Str::substrCount('laravelPHPFramework', 'a', 1, 2));
        self::assertSame(
            3,
            Str::substrCount('laravelPHPFramework', 'a', 1, -2),
        );
        self::assertSame(
            1,
            Str::substrCount('laravelPHPFramework', 'a', -10, -3),
        );

        self::assertSame(
            3,
            Str::substrCount('سلام سلام سلام', 'سلام'),
        );
        self::assertSame(
            2,
            Str::substrCount('سلام سلام سلام', 'سلام', 5),
        );
        self::assertSame(
            3,
            Str::substrCount('سلام سلام سلام', 'سلام', 0, 14),
        );
        self::assertSame(
            1,
            Str::substrCount('سلام سلام سلام', 'سلام', 5, 4),
        );
        self::assertSame(
            1,
            Str::substrCount('سلام سلام سلام', 'سلام', -4),
        );
        self::assertSame(2, Str::substrCount('ab🙂cd🙂ef', '🙂', 0, 6));
        self::assertSame(1, Str::substrCount('ab🙂cd🙂ef', '🙂', 3));
        self::assertSame(2, Str::substrCount('ab🙂cd🙂ef', '🙂', 1, -1));
    }

    public function testPosition(): void {
        self::assertSame(7, Str::position('Hello, World!', 'W'));
        self::assertSame(10, Str::position('This is a test string.', 'test'));
        self::assertSame(
            23,
            Str::position('This is a test string, test again.', 'test', 15),
        );
        self::assertSame(0, Str::position('Hello, World!', 'Hello'));
        self::assertSame(7, Str::position('Hello, World!', 'World!'));
        self::assertSame(
            10,
            Str::position('This is a tEsT string.', 'tEsT', 0, 'UTF-8'),
        );
        self::assertSame(7, Str::position('Hello, World!', 'W', -6));
        self::assertSame(
            18,
            Str::position(
                'Äpfel, Birnen und Kirschen',
                'Kirschen',
                -10,
                'UTF-8',
            ),
        );
        self::assertSame(9, Str::position('@%€/=!"][$', '$', 0, 'UTF-8'));
        self::assertNull(Str::position('Hello, World!', 'w', 0, 'UTF-8'));
        self::assertNull(Str::position('Hello, World!', 'X', 0, 'UTF-8'));
        self::assertNull(Str::position('', 'test'));
        self::assertNull(Str::position('Hello, World!', 'X'));
    }

    public function testSubstrReplace(): void {
        self::assertSame('12:00', Str::substrReplace('1200', ':', 2, 0));
        self::assertSame(
            'The Laravel Framework',
            Str::substrReplace('The Framework', 'Laravel ', 4, 0),
        );
        self::assertSame(
            'Laravel – The PHP Framework for Web Artisans',
            Str::substrReplace(
                'Laravel Framework',
                '– The PHP Framework for Web Artisans',
                8,
            ),
        );
        // test edge cases with negative offset or length
        self::assertSame('1567', Str::substrReplace('1234', '567', -3, 3));
        self::assertSame('125674', Str::substrReplace('1234', '567', 2, -1));
        self::assertSame('125674', Str::substrReplace('1234', '567', -2, -1));
    }

    public function testSubstrReplaceWithMultibyte(): void {
        self::assertSame('kengä', Str::substrReplace('kenkä', 'ng', -3, 2));
        self::assertSame('kenga', Str::substrReplace('kenka', 'ng', -3, 2));
    }

    public function testSubstrReplaceWithArrays(): void {
        self::assertSame(
            dict[0 => 'INV-****', 1 => 'INV-****'],
            Str::substrReplace(
                vec['INV-1234', 'INV-5678'],
                vec['****', '****'],
                vec[4, 4],
                vec[4, 4],
            ),
        );

        self::assertSame(
            dict['first' => 'aXc', 'second' => 'Yef', 'third' => ''],
            Str::substrReplace(
                dict['first' => 'abc', 'second' => 'def', 'third' => 'ghi'],
                vec['X', 'Y'],
                vec[1],
                vec[1, 1],
            ),
        );

        self::assertSame(
            'kengä',
            Str::substrReplace('kenkä', vec['ng'], -3, 2),
        );
        self::assertSame('ac', Str::substrReplace('abc', vec[], 1, 1));
        self::assertSame(
            dict[0 => 'kengä', 1 => 'БXДЖ'],
            Str::substrReplace(
                vec['kenkä', 'БГДЖ'],
                vec['ng', 'X'],
                vec[-3, 1],
                vec[2, 1],
            ),
        );
        self::assertSame(
            dict[0 => 'kXnkä', 1 => 'БXДЖ'],
            Str::substrReplace(vec['kenkä', 'БГДЖ'], 'X', 1, 1),
        );
        self::assertSame(
            dict[0 => 'keX', 1 => 'БГX'],
            Str::substrReplace(vec['kenkä', 'БГДЖ'], 'X', 2),
        );
        self::assertSame(
            dict['first' => 'aXc', 'second' => 'deY'],
            Str::substrReplace(
                dict['first' => 'abc', 'second' => 'def'],
                dict['second' => 'X', 'first' => 'Y'],
                dict[10 => 1, 20 => 2],
                dict[30 => 1, 40 => 1],
            ),
        );
    }

    public function testSubstrReplaceWithArrayOffsetRequiresArraySubject(
    ): void {
        self::assertThrows(
            \TypeError::class,
            () ==> Str::substrReplace('abc', 'X', vec[1], 1),
        );
    }

    public function testSubstrReplaceWithArrayLengthRequiresArraySubject(
    ): void {
        self::assertThrows(
            \TypeError::class,
            () ==> Str::substrReplace('abc', 'X', 1, vec[1]),
        );
    }

    public function testTake(): void {
        self::assertSame('ab', Str::take('abcdef', 2));
        self::assertSame('ef', Str::take('abcdef', -2));
        self::assertSame('', Str::take('abcdef', 0));
        self::assertSame('', Str::take('', 2));
        self::assertSame('abcdef', Str::take('abcdef', 10));
        self::assertSame('abcdef', Str::take('abcdef', 6));
        self::assertSame('ü', Str::take('üöä', 1));
    }

    public function testLcfirst(): void {
        self::assertSame('laravel', Str::lcfirst('Laravel'));
        self::assertSame(
            'laravel framework',
            Str::lcfirst('Laravel framework'),
        );
        self::assertSame('мама', Str::lcfirst('Мама'));
        self::assertSame(
            'мама мыла раму',
            Str::lcfirst('Мама мыла раму'),
        );
    }

    public function testUcfirst(): void {
        self::assertSame('Laravel', Str::ucfirst('laravel'));
        self::assertSame(
            'Laravel framework',
            Str::ucfirst('laravel framework'),
        );
        self::assertSame('Мама', Str::ucfirst('мама'));
        self::assertSame(
            'Мама мыла раму',
            Str::ucfirst('мама мыла раму'),
        );
    }

    public function testUcwords(): void {
        self::assertSame('Laravel', Str::ucwords('laravel'));
        self::assertSame(
            'Laravel Framework',
            Str::ucwords('laravel framework'),
        );
        self::assertSame(
            'Laravel-Framework',
            Str::ucwords('laravel-framework', '-'),
        );
        self::assertSame('Мама', Str::ucwords('мама'));
        self::assertSame(
            'Мама Мыла Раму',
            Str::ucwords('мама мыла раму'),
        );
        self::assertSame('JJ Watt', Str::ucwords('JJ watt'));
    }

    public function testUcsplit(): void {
        self::assertSame(
            vec['Laravel_p_h_p_framework'],
            Str::ucsplit('Laravel_p_h_p_framework'),
        );
        self::assertSame(
            vec['Laravel_', 'P_h_p_framework'],
            Str::ucsplit('Laravel_P_h_p_framework'),
        );
        self::assertSame(
            vec['laravel', 'P', 'H', 'P', 'Framework'],
            Str::ucsplit('laravelPHPFramework'),
        );
        self::assertSame(
            vec['Laravel-ph', 'P-framework'],
            Str::ucsplit('Laravel-phP-framework'),
        );

        self::assertSame(
            vec['Żółta', 'Łódka'],
            Str::ucsplit('ŻółtaŁódka'),
        );
        self::assertSame(
            vec['sind', 'Öde', 'Und', 'So'],
            Str::ucsplit('sindÖdeUndSo'),
        );
        self::assertSame(
            vec['Öffentliche', 'Überraschungen'],
            Str::ucsplit('ÖffentlicheÜberraschungen'),
        );
    }

    public function testAsciiNull(): void {
        self::assertSame('', Str::ascii(''));
        self::assertTrue(Str::isAscii(''));
        self::assertSame('', Str::slug(''));
    }

    public function testPadBoth(): void {
        self::assertSame('__Alien___', Str::padBoth('Alien', 10, '_'));
        self::assertSame('  Alien   ', Str::padBoth('Alien', 10));
        self::assertSame(
            '  ❤MultiByte☆   ',
            Str::padBoth('❤MultiByte☆', 16),
        );
        self::assertSame(
            '❤☆❤MultiByte☆❤☆❤',
            Str::padBoth('❤MultiByte☆', 16, '❤☆'),
        );
    }

    public function testPadLeft(): void {
        self::assertSame('-=-=-Alien', Str::padLeft('Alien', 10, '-='));
        self::assertSame('     Alien', Str::padLeft('Alien', 10));
        self::assertSame(
            '     ❤MultiByte☆',
            Str::padLeft('❤MultiByte☆', 16),
        );
        self::assertSame(
            '❤☆❤☆❤❤MultiByte☆',
            Str::padLeft('❤MultiByte☆', 16, '❤☆'),
        );
    }

    public function testPadRight(): void {
        self::assertSame('Alien-=-=-', Str::padRight('Alien', 10, '-='));
        self::assertSame('Alien     ', Str::padRight('Alien', 10));
        self::assertSame(
            '❤MultiByte☆     ',
            Str::padRight('❤MultiByte☆', 16),
        );
        self::assertSame(
            '❤MultiByte☆❤☆❤☆❤',
            Str::padRight('❤MultiByte☆', 16, '❤☆'),
        );
    }

    public function testSwapKeywords(): void {
        self::assertSame(
            'PHP 8 is fantastic',
            Str::swap(
                dict[
                    'PHP' => 'PHP 8',
                    'awesome' => 'fantastic',
                ],
                'PHP is awesome',
            ),
        );

        self::assertSame(
            'foo bar baz',
            Str::swap(
                dict[
                    'ⓐⓑ' => 'baz',
                ],
                'foo bar ⓐⓑ',
            ),
        );
    }

    public function testWordCount(): void {
        self::assertEquals(2, Str::wordCount('Hello, world!'));
        self::assertEquals(
            10,
            Str::wordCount(
                'Hi, this is my first contribution to the Laravel framework.',
            ),
        );

        // str_word_count() without $characters does not reliably handle
        // multibyte strings — results depend on the system locale's
        // isalpha() behavior (e.g. macOS 15+ changed LC_CTYPE defaults).
        // See php/php-src#19828.
        self::assertEquals(
            \str_word_count('мама'),
            Str::wordCount('мама'),
        );
        self::assertEquals(
            \str_word_count('мама мыла раму'),
            Str::wordCount('мама мыла раму'),
        );

        $cyrillic =
            'абвгдеёжзийклмнопрстуфхцчшщъыьэюяАБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ';
        self::assertEquals(1, Str::wordCount('мама', $cyrillic));
        self::assertEquals(
            3,
            Str::wordCount('мама мыла раму', $cyrillic),
        );

        self::assertEquals(1, Str::wordCount('МАМА', $cyrillic));
        self::assertEquals(
            3,
            Str::wordCount('МАМА МЫЛА РАМУ', $cyrillic),
        );
    }

    public function testWordWrap(): void {
        self::assertSame(
            'Hello<br />World',
            Str::wordWrap('Hello World', 3, '<br />'),
        );
        self::assertSame(
            'Hel<br />lo<br />Wor<br />ld',
            Str::wordWrap('Hello World', 3, '<br />', true),
        );

        self::assertSame(
            '❤Multi<br />Byte☆❤☆❤☆❤',
            Str::wordWrap('❤Multi Byte☆❤☆❤☆❤', 3, '<br />'),
        );

        self::assertSame(
            'žltý kôň',
            Str::wordWrap('žltý kôň', 8, "\n"),
        );
        self::assertSame(
            "žltý\nkôň",
            Str::wordWrap('žltý kôň', 4, "\n", true),
        );
        self::assertSame("žl\ntý", Str::wordWrap('žltý', 2, "\n", true));
        self::assertSame(
            "😀😀\n😀😀",
            Str::wordWrap('😀😀😀😀', 2, "\n", true),
        );
        self::assertSame("éA\x1ABé", Str::wordWrap('é é', 1, "A\x1AB"));
        self::assertSame(
            '❤Mu<br />lti<br />Byt<br />e☆❤<br />☆❤☆<br />❤',
            Str::wordWrap('❤Multi Byte☆❤☆❤☆❤', 3, '<br />', true),
        );
    }

    public function validUuidList(): vec<vec<string>> {
        return vec[
            vec['a0a2a2d2-0b87-4a18-83f2-2529882be2de'],
            vec['145a1e72-d11d-11e8-a8d5-f2801f1b9fd1'],
            vec['00000000-0000-0000-0000-000000000000'],
            vec['e60d3f48-95d7-4d8d-aad0-856f29a27da2'],
            vec['ff6f8cb0-c57d-11e1-9b21-0800200c9a66'],
            vec['ff6f8cb0-c57d-21e1-9b21-0800200c9a66'],
            vec['ff6f8cb0-c57d-31e1-9b21-0800200c9a66'],
            vec['ff6f8cb0-c57d-41e1-9b21-0800200c9a66'],
            vec['ff6f8cb0-c57d-51e1-9b21-0800200c9a66'],
            vec['FF6F8CB0-C57D-11E1-9B21-0800200C9A66'],
        ];
    }

    public function invalidUuidList(): vec<vec<string>> {
        return vec[
            vec['not a valid uuid so we can test this'],
            vec['zf6f8cb0-c57d-11e1-9b21-0800200c9a66'],
            vec["145a1e72-d11d-11e8-a8d5-f2801f1b9fd1\n"],
            vec['145a1e72-d11d-11e8-a8d5-f2801f1b9fd1 '],
            vec[' 145a1e72-d11d-11e8-a8d5-f2801f1b9fd1'],
            vec['145a1e72-d11d-11e8-a8d5-f2z01f1b9fd1'],
            vec['3f6f8cb0-c57d-11e1-9b21-0800200c9a6'],
            vec['af6f8cb-c57d-11e1-9b21-0800200c9a66'],
            vec['af6f8cb0c57d11e19b210800200c9a66'],
            vec['ff6f8cb0-c57da-51e1-9b21-0800200c9a66'],
        ];
    }

    public function uuidVersionList(): vec<vec<mixed>> {
        return vec[
            vec['00000000-0000-0000-0000-000000000000', null, true],
            vec['00000000-0000-0000-0000-000000000000', 0, true],
            vec['00000000-0000-0000-0000-000000000000', 1, false],
            vec['00000000-0000-0000-0000-000000000000', 42, false],
            vec['145a1e72-d11d-11e8-a8d5-f2801f1b9fd1', null, true],
            vec['145a1e72-d11d-11e8-a8d5-f2801f1b9fd1', 1, true],
            vec['145a1e72-d11d-11e8-a8d5-f2801f1b9fd1', 4, false],
            vec['145a1e72-d11d-11e8-a8d5-f2801f1b9fd1', 42, false],
            vec['ff6f8cb0-c57d-21e1-9b21-0800200c9a66', null, true],
            vec['ff6f8cb0-c57d-21e1-9b21-0800200c9a66', 1, false],
            vec['ff6f8cb0-c57d-21e1-9b21-0800200c9a66', 2, true],
            vec['ff6f8cb0-c57d-21e1-9b21-0800200c9a66', 42, false],
            vec['76a4ba72-cc4e-3e1d-b52d-856382f408c3', null, true],
            vec['76a4ba72-cc4e-3e1d-b52d-856382f408c3', 1, false],
            vec['76a4ba72-cc4e-3e1d-b52d-856382f408c3', 3, true],
            vec['76a4ba72-cc4e-3e1d-b52d-856382f408c3', 42, false],
            vec['a0a2a2d2-0b87-4a18-83f2-2529882be2de', null, true],
            vec['a0a2a2d2-0b87-4a18-83f2-2529882be2de', 1, false],
            vec['a0a2a2d2-0b87-4a18-83f2-2529882be2de', 4, true],
            vec['a0a2a2d2-0b87-4a18-83f2-2529882be2de', 42, false],
            vec['d3b2b5a9-d433-5c58-b038-4fa13696e357', null, true],
            vec['d3b2b5a9-d433-5c58-b038-4fa13696e357', 1, false],
            vec['d3b2b5a9-d433-5c58-b038-4fa13696e357', 5, true],
            vec['d3b2b5a9-d433-5c58-b038-4fa13696e357', 42, false],
            vec['1ef97d97-b5ab-67d8-9f12-5600051f1387', null, true],
            vec['1ef97d97-b5ab-67d8-9f12-5600051f1387', 1, false],
            vec['1ef97d97-b5ab-67d8-9f12-5600051f1387', 6, true],
            vec['1ef97d97-b5ab-67d8-9f12-5600051f1387', 42, false],
            vec['0192e4b9-92eb-7aec-8707-1becfb1e3eb7', null, true],
            vec['0192e4b9-92eb-7aec-8707-1becfb1e3eb7', 1, false],
            vec['0192e4b9-92eb-7aec-8707-1becfb1e3eb7', 7, true],
            vec['0192e4b9-92eb-7aec-8707-1becfb1e3eb7', 42, false],
            vec['07e80a1f-1629-831f-811f-c595103c91b5', null, true],
            vec['07e80a1f-1629-831f-811f-c595103c91b5', 1, false],
            vec['07e80a1f-1629-831f-811f-c595103c91b5', 8, true],
            vec['07e80a1f-1629-831f-811f-c595103c91b5', 42, false],
            vec['FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF', null, true],
            vec['FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF', 1, false],
            vec['FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF', 42, false],
            vec['FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF', 'max', true],
            vec['a0a2a2d2-0b87-4a18-83f2-2529882be2de', null, true],
            vec['a0a2a2d2-0b87-4a18-83f2-2529882be2de', 1, false],
            vec['a0a2a2d2-0b87-4a18-83f2-2529882be2de', 4, true],
            vec['a0a2a2d2-0b87-4a18-83f2-2529882be2de', 42, false],
            vec['zf6f8cb0-c57d-11e1-9b21-0800200c9a66', null, false],
            vec['zf6f8cb0-c57d-11e1-9b21-0800200c9a66', 1, false],
            vec['zf6f8cb0-c57d-11e1-9b21-0800200c9a66', 4, false],
            vec['zf6f8cb0-c57d-11e1-9b21-0800200c9a66', 42, false],
        ];
    }

    public function strContainsProvider(): vec<vec<mixed>> {
        return vec[
            vec['Taylor', 'ylo', true, true],
            vec['Taylor', 'ylo', true, false],
            vec['Taylor', 'taylor', true, true],
            vec['Taylor', 'taylor', false, false],
            vec['Taylor', vec['ylo'], true, true],
            vec['Taylor', vec['ylo'], true, false],
            vec['Taylor', vec['xxx', 'ylo'], true, true],
            vec['Taylor', new Collection(vec['xxx', 'ylo']), true, true],
            vec['Taylor', vec['xxx', 'ylo'], true, false],
            vec['Taylor', 'xxx', false],
            vec['Taylor', vec['xxx'], false],
            vec['Taylor', '', false],
            vec['', '', false],
        ];
    }

    public function strContainsAllProvider(): vec<vec<mixed>> {
        return vec[
            vec['Taylor Otwell', vec['taylor', 'otwell'], false, false],
            vec['Taylor Otwell', vec['taylor', 'otwell'], true, true],
            vec['Taylor Otwell', vec['taylor'], false, false],
            vec['Taylor Otwell', vec['taylor'], true, true],
            vec['Taylor Otwell', vec['taylor', 'xxx'], false, false],
            vec['Taylor Otwell', vec['taylor', 'xxx'], false, true],
            vec['Taylor Otwell', vec[], false, false],
        ];
    }

    public function strDoesntContainProvider(): vec<vec<mixed>> {
        return vec[
            vec['Tar', 'ylo', true, true],
        ];
    }

    public function testRepeat(): void {
        self::assertSame('', Str::repeat('Hello', 0));
        self::assertSame('Hello', Str::repeat('Hello', 1));
        self::assertSame('aaaaa', Str::repeat('a', 5));
        self::assertSame('', Str::repeat('', 5));
    }

    public function testRepeatWhenTimesIsNegative(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> Str::repeat('Hello', -2),
        );
    }

    public function testResetFactoryState(): void {
        Str::createRandomStringsUsing($length ==> 'random:'.(string)$length);

        self::assertSame('random:7', Str::random(7));

        Str::resetFactoryState();

        self::assertNotSame('random:7', Str::random(7));
    }

    public function testPasswordCreation(): void {
        self::assertSame(32, Str\length(Str::password()));

        self::assertStringNotContainsString(' ', Str::password());
        self::assertStringContainsString(
            ' ',
            Str::password(32, true, true, true, true),
        );

        self::assertTrue(Str::contains(
            Str::password(),
            vec['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'],
        ));
    }

    public function testPasswordReturnsExactLengthWhenBelowPoolCount(): void {
        self::assertSame(1, Str\length(Str::password(1)));
        self::assertSame(2, Str\length(Str::password(2)));
        self::assertSame(3, Str\length(Str::password(3)));
    }

    public function testPasswordWithZeroOrNegativeLengthReturnsEmptyString(
    ): void {
        self::assertSame('', Str::password(0));
        self::assertSame('', Str::password(-2));
    }

    public function testPasswordThrowsWhenNoPoolsEnabled(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> Str::password(32, false, false, false, false),
        );
    }

    public function testToBase64(): void {
        self::assertSame(\base64_encode('foo'), Str::toBase64('foo'));
        self::assertSame(\base64_encode('foobar'), Str::toBase64('foobar'));
    }

    public function testFromBase64(): void {
        self::assertSame('foo', Str::fromBase64(\base64_encode('foo')));
        self::assertSame(
            'foobar',
            Str::fromBase64(\base64_encode('foobar'), true),
        );
    }

    public function dataProviderChopStart(): dict<string, vec<mixed>> {
        return dict[
            'empty subject and needle' => vec['', '', ''],
            'empty needle leaves subject' => vec['Laravel', '', 'Laravel'],
            'first matching needle from array is removed' =>
                vec['Ship it', vec['', 'Ship '], 'it'],
            'standard http prefix removed' =>
                vec['http://laravel.com', 'http://', 'laravel.com'],
            'prefix only removed once at start' =>
                vec['http://-http://', 'http://', '-http://'],
            'non-matching partial prefix is ignored' =>
                vec['http://laravel.com', 'htp:/', 'http://laravel.com'],
            'different non-matching prefix is ignored' =>
                vec['http://laravel.com', 'http://www.', 'http://laravel.com'],
            'prefix not at start is ignored' =>
                vec['http://laravel.com', '-http://', 'http://laravel.com'],
            'matching prefix selected from array' => vec[
                'http://laravel.com',
                vec['https://', 'http://'],
                'laravel.com',
            ],
            'first matching prefix in ordered array used' => vec[
                'http://www.laravel.com',
                vec['http://', 'www.'],
                'www.laravel.com',
            ],
            'http removed from complex host' =>
                vec['http://http-is-fun.test', 'http://', 'http-is-fun.test'],
            'emoji prefix removed' => vec['🌊✋', '🌊', '✋'],
            'emoji needle without prefix match is ignored' =>
                vec['🌊✋', '✋', '🌊✋'],
            'first emoji removed from emoji sequence' =>
                vec['🚀🌟💫', '🚀', '🌟💫'],
            'multibyte emoji sequence prefix removed' =>
                vec['🚀🌟💫', '🚀🌟', '💫'],
            'japanese prefix removed' =>
                vec['こんにちは世界', 'こんにちは', '世界'],
            'chinese prefix removed' => vec['你好世界', '你好', '世界'],
            'arabic prefix removed' =>
                vec['مرحبا بك', 'مرحبا ', 'بك'],
            'mixed emoji and ascii prefix removed' =>
                vec['🎉Laravel', '🎉', 'Laravel'],
            'mixed ascii and emoji prefix removed' =>
                vec['Hello🌍World', 'Hello🌍', 'World'],
            'multibyte prefix selected from array' =>
                vec['🌊✋🎉', vec['🚀', '🌊'], '✋🎉'],
            'multibyte prefix selected from mixed array' => vec[
                'こんにちは世界',
                vec['Hello', 'こんにちは'],
                '世界',
            ],
        ];
    }

    <<DataProvider('dataProviderChopStart')>>
    public function testChopStart(
        string $subject,
        StringOrIterable $needle,
        string $expected,
    ): void {
        self::assertSame($expected, Str::chopStart($subject, $needle));
    }

    public function dataProviderChopEnd(): dict<string, vec<mixed>> {
        return dict[
            'empty string with empty needle' => vec['', '', ''],
            'empty needle leaves subject unchanged' =>
                vec['Laravel', '', 'Laravel'],
            'matching needle selected from array' =>
                vec['Ship it', vec['', ' it'], 'Ship'],
            'file extension removed' =>
                vec['path/to/file.php', '.php', 'path/to/file'],
            'suffix removed from repeated extension segment' =>
                vec['.php-.php', '.php', '.php-'],
            'partial non-matching suffix is ignored' =>
                vec['path/to/file.php', '.ph', 'path/to/file.php'],
            'different non-matching suffix is ignored' =>
                vec['path/to/file.php', 'foo.php', 'path/to/file.php'],
            'near-matching suffix is ignored' =>
                vec['path/to/file.php', '.php-', 'path/to/file.php'],
            'matching suffix selected from array' =>
                vec['path/to/file.php', vec['.html', '.php'], 'path/to/file'],
            'first matching suffix in ordered array used' =>
                vec['path/to/file.php', vec['.php', 'file'], 'path/to/file'],
            'suffix removed from complex path' =>
                vec['path/to/php.php', '.php', 'path/to/php'],
            'emoji suffix removed' => vec['✋🌊', '🌊', '✋'],
            'emoji needle without suffix match is ignored' =>
                vec['✋🌊', '✋', '✋🌊'],
            'last emoji removed from emoji sequence' =>
                vec['🌟💫🚀', '🚀', '🌟💫'],
            'multibyte emoji sequence suffix removed' =>
                vec['🌟💫🚀', '💫🚀', '🌟'],
            'japanese suffix removed' =>
                vec['世界こんにちは', 'こんにちは', '世界'],
            'chinese suffix removed' => vec['世界你好', '你好', '世界'],
            'arabic suffix removed' =>
                vec['بك مرحبا', ' مرحبا', 'بك'],
            'mixed ascii and emoji suffix removed' =>
                vec['Laravel🎉', '🎉', 'Laravel'],
            'mixed emoji and ascii suffix removed' =>
                vec['Hello🌍World', 'World', 'Hello🌍'],
            'multibyte suffix selected from array' =>
                vec['🎉✋🌊', vec['🚀', '🌊'], '🎉✋'],
            'multibyte suffix selected from mixed array' => vec[
                '世界こんにちは',
                vec['Hello', 'こんにちは'],
                '世界',
            ],
        ];
    }

    <<DataProvider('dataProviderChopEnd')>>
    public function testChopEnd(
        string $subject,
        StringOrIterable $needle,
        string $expected,
    ): void {
        self::assertSame($expected, Str::chopEnd($subject, $needle));
    }

    public function testReplaceMatches(): void {
        // Test basic string replacement
        self::assertSame(
            'foo bar bar',
            Str::replaceMatches('/baz/', 'bar', 'foo baz bar'),
        );
        self::assertSame(
            'foo baz baz',
            Str::replaceMatches('/404/', 'found', 'foo baz baz'),
        );

        // Test with array of patterns
        self::assertSame(
            'foo XXX YYY',
            Str::replaceMatches(
                vec['/bar/', '/baz/'],
                vec['XXX', 'YYY'],
                'foo bar baz',
            ),
        );

        // Test with callback
        $result = Str::replaceMatches(
            '/ba(.)/',
            $match ==> 'ba'.Str\uppercase($match[1] ?? ''),
            'foo baz bar',
        );

        self::assertSame('foo baZ baR', $result);

        $result = Str::replaceMatches(
            '/(\d+)/',
            $match ==> (string)((int)($match[1] ?? '0') * 2),
            'foo 123 bar 456',
        );

        self::assertSame('foo 246 bar 912', $result);

        // Test with limit parameter
        self::assertSame(
            'foo baz baz',
            Str::replaceMatches('/ba(.)/', 'ba$1', 'foo baz baz', 1),
        );

        $result = Str::replaceMatches(
            '/ba(.)/',
            $match ==> 'ba'.Str\uppercase($match[1] ?? ''),
            'foo baz baz bar',
            1,
        );

        self::assertSame('foo baZ baz bar', $result);
    }

    public function testCounted(): void {
        self::assertSame('1 order', Str::counted('order', 1));
        self::assertSame('2 orders', Str::counted('order', 2));
        self::assertSame('0 orders', Str::counted('order', 0));
        self::assertSame('1 child', Str::counted('child', 1));
        self::assertSame('3 children', Str::counted('child', 3));
        self::assertSame('1,000 orders', Str::counted('order', 1000));
        self::assertSame('1 order', Str::counted('order', vec['a']));
        self::assertSame('2 orders', Str::counted('order', vec['a', 'b']));
    }

    public function testPlural(): void {
        self::assertSame('Laracon', Str::plural('Laracon', 1));
        self::assertSame('Laracon', Str::plural('Laracon', vec[2025]));

        self::assertSame('Laracons', Str::plural('Laracon', 3));
        self::assertSame('Laracons', Str::plural('Laracon', vec[2024, 2025]));

        self::assertSame('1 Laracon', Str::plural('Laracon', 1, true));
        self::assertSame('1 Laracon', Str::plural('Laracon', vec[2025], true));

        self::assertSame('1,000 Laracons', Str::plural('Laracon', 1000, true));
        self::assertSame(
            '2 Laracons',
            Str::plural('Laracon', vec[2024, 2025], true),
        );
    }

    public function testPluralPascal(): void {
        // Test basic functionality with default count
        self::assertSame('UserGroups', Str::pluralPascal('UserGroup'));
        self::assertSame(
            'ProductCategories',
            Str::pluralPascal('ProductCategory'),
        );

        // Test with different count values and array
        self::assertSame(
            'UserGroups',
            Str::pluralPascal('UserGroup', 0),
        ); // plural
        self::assertSame(
            'UserGroup',
            Str::pluralPascal('UserGroup', 1),
        ); // singular
        self::assertSame(
            'UserGroups',
            Str::pluralPascal('UserGroup', 2),
        ); // plural
        self::assertSame(
            'UserGroups',
            Str::pluralPascal('UserGroup', vec[]),
        ); // plural (empty array count is 0)

        // Test with Countable
        $countable = new SupportStrTestCountable();

        self::assertSame(
            'UserGroups',
            Str::pluralPascal('UserGroup', $countable),
        );
    }

    public function testPluralStudly(): void {
        self::assertSame('VerifiedHumans', Str::pluralStudly('VerifiedHuman'));
        self::assertSame('UserFeedback', Str::pluralStudly('UserFeedback'));
        self::assertSame(
            'VerifiedHuman',
            Str::pluralStudly('VerifiedHuman', 1),
        );
        self::assertSame(
            'VerifiedHumans',
            Str::pluralStudly('VerifiedHuman', 2),
        );
    }

    public function testSingular(): void {
        self::assertSame('child', Str::singular('children'));
        self::assertSame('mouse', Str::singular('mice'));
        self::assertSame('Laracon', Str::singular('Laracons'));
    }
}

// The anonymous Countable of testPluralPascal.
final class SupportStrTestCountable implements \Countable {
    public function count(): int {
        return 3;
    }
}

<<__EntryPoint>>
async function laravel_support_str_test(): Awaitable<void> {
    await (new SupportStrTest())->run();
}
