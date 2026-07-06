"""
train_bubble_classifier.py

------------------------------------------------------------------------------
WHERE THIS FITS IN THE PIPELINE (read this before running anything)
------------------------------------------------------------------------------
OmrBubbleScanner.kt already does the right thing for the common case: warp
the sheet, adaptive-threshold it, compute a fill ratio per bubble, and pick
the darkest one -- IF its lead over the second-darkest bubble clears
CONFIDENCE_GAP. That's classical OMR and it's the correct tool for "clearly
filled" vs "clearly blank."

Where it currently just shrugs is resolveQuestion()'s "low" confidence
branch: two bubbles have close fill ratios (light shading, a half-erased
mark, a stray pen tap). Right now that case returns the higher of the two
ratios labeled "low" and asks a human to review it. A CNN is a genuinely
good tool for THAT specific sub-problem, because "does this look like a
mark a student intended to make" is a pattern-recognition judgment call,
not a simple threshold -- which is exactly the kind of problem your CNN
section (convolutions, ReLU, max pooling, CNN architectures) covers.

This script is NOT meant to replace the existing pipeline. It trains a
small binary classifier (filled vs unfilled) meant to be called ONLY when
the classical scorer already flagged a bubble as ambiguous, as a smarter
second opinion, not a first pass over every bubble on every scan (that
would be slower and unnecessary for the ~95% of marks that are unambiguous
already).

------------------------------------------------------------------------------
WHY SYNTHETIC DATA
------------------------------------------------------------------------------
There's no large hand-labeled dataset of real scanned bubbles sitting
around, and collecting one (photograph hundreds of real filled-in sheets,
label every bubble by hand) is a much bigger project than training the
model itself. Instead, this generates bubbles programmatically with known
ground-truth fill fractions, plus the kinds of noise a phone camera photo
actually introduces: blur, uneven lighting, JPEG-style speckle, slight
rotation, off-center marks, partial erasures. This is the same idea as
using EMNIST for handwritten-character recognition instead of hand-
labeling your own dataset from scratch -- a stand-in for real data that's
good enough to bootstrap a first model.

If you later have access to real ambiguous bubbles pulled from actual scans
(e.g. save crops whenever confidence == "low" during real use, with the
teacher's manual correction as the label), swap load_synthetic_dataset()
for those -- real examples will always beat synthetic ones once you have
enough of them.

------------------------------------------------------------------------------
USAGE
------------------------------------------------------------------------------
    pip install tensorflow numpy pillow --break-system-packages
    python train_bubble_classifier.py

Produces:
    bubble_classifier.tflite   <- drop into android/app/src/main/assets/

------------------------------------------------------------------------------
INTEGRATION SKETCH (not done in this script -- a separate step)
------------------------------------------------------------------------------
1. Add the TFLite Android dependency to app/build.gradle.kts:
       implementation("org.tensorflow:tensorflow-lite:2.14.0")
2. Bundle bubble_classifier.tflite under app/src/main/assets/.
3. In OmrBubbleScanner.kt's resolveQuestion(), when the gap check falls
   into the "low" branch, crop the top-2 candidate bubbles out of `thresh`
   (or better, out of the original grayscale `gray` before thresholding --
   the CNN can use grayscale detail a binary mask throws away), resize each
   to 32x32, run them through the TFLite Interpreter, and use whichever the
   model scores higher as a tie-breaker -- but keep it labeled "low"
   confidence in the UI either way, since even a good tie-breaker on a
   genuinely ambiguous mark is still worth a teacher's glance.
"""

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

IMG_SIZE = 32
RNG = np.random.default_rng(seed=42)


# ------------------------------------------------------------------------
# 1. Synthetic bubble generator
# ------------------------------------------------------------------------
def make_bubble(
    fill_frac: float,
    blur_radius: float,
    noise_level: float,
    offset: tuple[int, int],
    rotation_deg: float,
    smudge: bool,
) -> np.ndarray:
    """Renders one synthetic bubble crop as a 32x32 grayscale array in
    [0, 255], mimicking what a warped, adaptive-thresholded region around
    one printed answer bubble looks like on a real photographed sheet.

    fill_frac: how much of the bubble's interior is "shaded" (0 = empty
    circle outline only, 1 = fully shaded). Real pencil marks are rarely
    perfectly even, so the shading itself gets per-pixel speckle rather
    than a flat fill.
    """
    # Render at 4x supersampling then downscale -- gives smoother circle
    # edges than drawing directly at 32x32, closer to how a real printed
    # circle looks after being photographed and warped.
    scale = 4
    size = IMG_SIZE * scale
    img = Image.new("L", (size, size), color=255)
    draw = ImageDraw.Draw(img)

    cx, cy = size // 2 + offset[0] * scale, size // 2 + offset[1] * scale
    r = int(size * 0.38)

    # Bubble outline (every printed bubble has one, filled or not).
    draw.ellipse([cx - r, cy - r, cx + r, cy + r], outline=0, width=scale)

    if fill_frac > 0:
        inner_r = r - scale
        fill_mask = Image.new("L", (size, size), 0)
        fmask_draw = ImageDraw.Draw(fill_mask)
        fmask_draw.ellipse(
            [cx - inner_r, cy - inner_r, cx + inner_r, cy + inner_r], fill=255
        )
        mask_arr = np.array(fill_mask, dtype=np.float32) / 255.0

        # Speckled shading rather than a flat fill: real pencil/pen marks
        # have texture, and a flat gray fill would let the model cheat on
        # a cue that doesn't exist in real photos.
        speckle = RNG.random((size, size))
        shade_val = 255 * (1 - fill_frac)
        shaded = np.where(speckle < fill_frac * 1.15, shade_val, 255).astype(
            np.float32
        )
        base = np.array(img, dtype=np.float32)
        img_arr = base * (1 - mask_arr) + shaded * mask_arr
        img = Image.fromarray(img_arr.astype(np.uint8))

    if smudge:
        # A partial erasure or a light stray mark near the bubble --
        # exactly the kind of thing that produces an ambiguous fill ratio
        # in the classical pipeline.
        draw = ImageDraw.Draw(img)
        sx = cx + RNG.integers(-r, r)
        sy = cy + RNG.integers(-r, r)
        sr = int(r * RNG.uniform(0.15, 0.4))
        smudge_val = int(RNG.uniform(120, 200))
        draw.ellipse([sx - sr, sy - sr, sx + sr, sy + sr], fill=smudge_val)

    if rotation_deg != 0:
        img = img.rotate(rotation_deg, fillcolor=255, resample=Image.BICUBIC)

    img = img.resize((IMG_SIZE, IMG_SIZE), Image.LANCZOS)

    if blur_radius > 0:
        img = img.filter(ImageFilter.GaussianBlur(blur_radius))

    arr = np.array(img, dtype=np.float32)
    if noise_level > 0:
        arr += RNG.normal(0, noise_level, arr.shape)
    arr = np.clip(arr, 0, 255)
    return arr.astype(np.uint8)


def load_synthetic_dataset(n_samples: int = 6000):
    """Builds X (n, 32, 32, 1) float32 in [0,1] and y (n,) int labels:
    0 = unfilled, 1 = filled. Ground truth is fill_frac > 0.5 -- deliberately
    the same midpoint the classical FILL_THRESHOLD in BubbleSheetScanner.kt
    uses, so this model is trained to agree with the same notion of "marked"
    rather than inventing a different one.
    """
    X = np.zeros((n_samples, IMG_SIZE, IMG_SIZE, 1), dtype=np.float32)
    y = np.zeros((n_samples,), dtype=np.int64)

    for i in range(n_samples):
        # Oversample the ambiguous middle range (0.3-0.7) since that's
        # exactly where this model needs to be good -- clear cases near 0
        # or 1 are already handled well by the classical threshold and
        # this model will never even be called for them in practice.
        if RNG.random() < 0.6:
            fill_frac = float(RNG.uniform(0.3, 0.7))
        else:
            fill_frac = float(RNG.choice([RNG.uniform(0, 0.15), RNG.uniform(0.85, 1.0)]))

        img = make_bubble(
            fill_frac=fill_frac,
            blur_radius=float(RNG.uniform(0, 1.2)),
            noise_level=float(RNG.uniform(0, 12)),
            offset=(int(RNG.integers(-2, 3)), int(RNG.integers(-2, 3))),
            rotation_deg=float(RNG.uniform(-8, 8)),
            smudge=bool(RNG.random() < 0.25),
        )
        X[i, :, :, 0] = img.astype(np.float32) / 255.0
        y[i] = 1 if fill_frac > 0.5 else 0

    return X, y


# ------------------------------------------------------------------------
# 2. Model -- small CNN, same shape of architecture you'd use for
#    MNIST/EMNIST: a couple of conv+pool blocks to build up features,
#    then dense layers to classify. This task is much simpler than digit
#    recognition (one circle, two classes) so it doesn't need to be big --
#    a large model here would mostly just overfit the synthetic data.
# ------------------------------------------------------------------------
def build_model():
    import tensorflow as tf
    from tensorflow.keras import layers, models

    model = models.Sequential(
        [
            layers.Input(shape=(IMG_SIZE, IMG_SIZE, 1)),
            layers.Conv2D(8, 3, activation="relu", padding="same"),
            layers.MaxPooling2D(2),
            layers.Conv2D(16, 3, activation="relu", padding="same"),
            layers.MaxPooling2D(2),
            layers.Flatten(),
            layers.Dense(32, activation="relu"),
            layers.Dropout(0.2),
            layers.Dense(2, activation="softmax"),
        ]
    )
    model.compile(
        optimizer="adam",
        loss="sparse_categorical_crossentropy",
        metrics=["accuracy"],
    )
    return model


def main():
    print("Generating synthetic dataset...")
    X, y = load_synthetic_dataset(n_samples=6000)
    split = int(0.85 * len(X))
    X_train, y_train = X[:split], y[:split]
    X_val, y_val = X[split:], y[split:]
    print(f"train={len(X_train)} val={len(X_val)}")

    print("Building model...")
    model = build_model()
    model.summary()

    print("Training...")
    model.fit(
        X_train,
        y_train,
        validation_data=(X_val, y_val),
        epochs=12,
        batch_size=64,
        verbose=2,
    )

    loss, acc = model.evaluate(X_val, y_val, verbose=0)
    print(f"Validation accuracy: {acc:.4f}")
    print(
        "Note: this is validation accuracy on SYNTHETIC data, not a "
        "guarantee of real-world accuracy. Treat it as 'did training work "
        "at all', not as the number to report -- validate against real "
        "ambiguous crops from actual scans before trusting this on device."
    )

    print("Exporting to TFLite...")
    import tensorflow as tf

    converter = tf.lite.TFLiteConverter.from_keras_model(model)
    converter.optimizations = [tf.lite.Optimize.DEFAULT]
    tflite_model = converter.convert()

    out_path = "bubble_classifier.tflite"
    with open(out_path, "wb") as f:
        f.write(tflite_model)
    print(f"Saved {out_path} -- copy this into android/app/src/main/assets/")


if __name__ == "__main__":
    main()