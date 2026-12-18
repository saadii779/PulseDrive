"""PulseDrive training pipeline: from exported trips to frozen per-car models.

The approach follows AutoPulseAI (github.com/Arslan30000/autoPulse-mobile), used with
permission: five-second windows, a held-out day for model choice, a frozen baseline,
three-window persistence and no score when the model is unsure. PulseDrive adds
outside temperature and AC as conditions, four fault families and CUSUM across trips.
"""

__version__ = "0.4.0"
