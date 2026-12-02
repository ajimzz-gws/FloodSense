"""The LSTM forecaster."""

from __future__ import annotations

import torch
from torch import nn


class FloodLSTM(nn.Module):
    """Encoder LSTM over the past 48 h, plus the known future tide.

    past   (B, 48, n_past)  -> LSTM -> last hidden state
    future (B, 12, n_fut)   -> flattened
    [hidden, future] -> MLP -> 12 outputs: scaled change in level
    from hour t to t+1 .. t+12 (predicting the change, not the level, makes
    persistence the starting point the model has to improve on).
    """

    def __init__(self, n_past: int, n_future: int, horizon: int,
                 hidden: int = 64, layers: int = 2, dropout: float = 0.2):
        super().__init__()
        self.lstm = nn.LSTM(n_past, hidden, num_layers=layers,
                            batch_first=True, dropout=dropout)
        self.head = nn.Sequential(
            nn.Linear(hidden + horizon * n_future, 128),
            nn.ReLU(),
            nn.Dropout(dropout),
            nn.Linear(128, horizon),
        )
        self.config = dict(n_past=n_past, n_future=n_future, horizon=horizon,
                           hidden=hidden, layers=layers, dropout=dropout)

    def forward(self, past: torch.Tensor, future: torch.Tensor) -> torch.Tensor:
        _, (h, _) = self.lstm(past)
        z = torch.cat([h[-1], future.flatten(1)], dim=1)
        return self.head(z)
