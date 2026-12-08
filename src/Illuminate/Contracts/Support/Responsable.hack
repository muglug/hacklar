namespace Illuminate\Contracts\Support;

interface Responsable {
    // Create an HTTP response that represents the object.
    public function toResponse(
        \Illuminate\Http\Request $request,
    ): \Illuminate\Http\Response;
}
