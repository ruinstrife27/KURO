/// Tries the quick way of getting something first, and the thorough way when
/// the quick one fails or takes too long.
///
/// [fast] gets [fastLimit] to answer. When it throws, or runs out of time,
/// [full] is run instead and its answer (or error) is the result. An error that
/// [isFinal] calls final (asking again would change nothing, for example a video
/// the service refuses to stream) is rethrown at once without running [full].
///
/// The quick attempt is left to finish by itself when it runs out of time, so
/// this never cancels a request half way.
Future<T> fastThenFull<T>({
  required Future<T> Function() fast,
  required Future<T> Function() full,
  Duration fastLimit = const Duration(seconds: 5),
  bool Function(Object error)? isFinal,
}) async {
  try {
    return await fast().timeout(fastLimit);
  } catch (error) {
    if (isFinal != null && isFinal(error)) rethrow;
    return full();
  }
}
