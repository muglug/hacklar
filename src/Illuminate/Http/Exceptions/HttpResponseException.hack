namespace Illuminate\Http\Exceptions;

use type Illuminate\Http\Response;

final class HttpResponseException extends \RuntimeException {
    public function __construct(
        private Response $response,
        ?\Exception $previous = null,
    ) {
        parent::__construct(
            $previous?->getMessage() ?? '',
            (int)($previous?->getCode() ?? 0),
            $previous,
        );
    }

    public function getResponse(): Response {
        return $this->response;
    }
}
