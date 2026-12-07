namespace Illuminate\Foundation;

use namespace HH\Lib\{C, Str};
use type Illuminate\Http\{Request, Response};
use type Illuminate\Validation\{AfterValidationCallback, Validator};

final class Precognition {
    public static function afterValidationHook(
        Request $request,
    ): AfterValidationCallback {
        return (Validator $validator) ==> {
            if (
                $request->header('Precognition-Validate-Only') is nonnull &&
                C\is_empty($validator->errors())
            ) self::success()->throwResponse();
        };
    }

    public static function success(): Response {
        return new Response(204, '', dict['Precognition-Success' => 'true']);
    }

    public static function prepareResponse(
        Request $request,
        Response $response,
    ): Response {
        if (!$request->handlesPrecognition()) return $response;
        $varyName = 'Vary';
        $vary = '';
        foreach ($response->headers as $name => $value) {
            if (Str\lowercase($name) !== 'vary') continue;
            $varyName = $name;
            $vary = $value;
            break;
        }
        if (
            !C\any(
                Str\split($vary, ','),
                $value ==> Str\lowercase(Str\trim($value)) === 'precognition',
            )
        ) {
            $response->headers[$varyName] =
                $vary === '' ? 'Precognition' : $vary.', Precognition';
        }

        return $request->isPrecognitive()
            ? $response->header('Precognition', 'true')
            : $response;
    }
}
