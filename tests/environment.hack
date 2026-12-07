namespace Hacklar\Test;

use namespace Hacklar;

<<__EntryPoint>>
function environment_test(): void {
    $path = \tempnam(\sys_get_temp_dir() as string, 'lara-env') as string;
    try {
        \putenv('LARA_TEST_EXISTING=server');
        \file_put_contents($path, <<<'ENV'
# Comments and export syntax
export LARA_TEST_EXISTING=file
LARA_TEST_N=42
LARA_TEST_FLAG=yes
LARA_TEST_TEXT="${LARA_TEST_EXISTING} ${LARA_TEST_N}\nend" # comment
LARA_TEST_LITERAL='${LARA_TEST_N}'
LARA_TEST_FRAGMENT=part#name # ignored
ENV
        );
        \Illuminate\Support\Env::load($path);
        invariant(
            \Illuminate\Support\Env::integer('LARA_TEST_N', 0) === 42 &&
                \Illuminate\Support\Env::flag('LARA_TEST_FLAG', false),
            'Typed configuration',
        );
        invariant(
            \getenv('LARA_TEST_TEXT') === "server 42\nend" &&
                \Illuminate\Support\Env::get('LARA_TEST_LITERAL', '') ===
                    '${LARA_TEST_N}' &&
                \Illuminate\Support\Env::get('LARA_TEST_FRAGMENT', '') ===
                    'part#name',
            'Environment precedence, escapes, comments and interpolation',
        );
        \file_put_contents($path, "LARA_TEST_PARTIAL=value\nINVALID ENTRY");
        try {
            \Illuminate\Support\Env::load($path);
            throw new \LogicException('Malformed file accepted');
        } catch (\HH\InvariantException $_) {
        }
        invariant(
            !(\getenv('LARA_TEST_PARTIAL') is string),
            'Invalid file applied no settings',
        );
        invariant(
            \Illuminate\Support\Env::getOrFail('LARA_TEST_N') === '42',
            'Required variable',
        );
        try {
            \Illuminate\Support\Env::getOrFail('LARA_TEST_MISSING');
            throw new \LogicException('Missing variable accepted');
        } catch (\RuntimeException $e) {
            invariant(
                $e->getMessage() ===
                    'Environment variable [LARA_TEST_MISSING] has no value.',
                'Missing variable message',
            );
        }
        \file_put_contents($path, "APP_NAME=Demo\nAPP_ENV=local\n\nDB_HOST=x");
        \Illuminate\Support\Env::writeVariable('APP_KEY', 'a b"c', $path);
        \Illuminate\Support\Env::writeVariables(
            dict['APP_ENV' => 'prod', 'MAIL_HOST' => '', 'DB_HOST' => 'y'],
            $path,
            true,
        );
        \Illuminate\Support\Env::writeVariable(
            'APP_NAME',
            'Other',
            $path,
            false,
        );
        invariant(
            \file_get_contents($path) ===
                "APP_NAME=Demo\nAPP_ENV=prod\nAPP_KEY='a b\"c'\n\nDB_HOST=y\n\nMAIL_HOST=",
            'Written environment file',
        );
    } finally {
        \unlink($path);
    }
}
