package com.music.kuro

import androidx.core.content.FileProvider

/**
 * Dedicated FileProvider subclass for downloaded KURO release APKs so our
 * manifest provider never collides with third-party plugin FileProviders.
 */
class KuroUpdateFileProvider : FileProvider()
