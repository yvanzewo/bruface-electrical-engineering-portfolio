import numpy as np
import matplotlib.pyplot as plt

from sklearn.datasets import load_iris
from sklearn.model_selection import train_test_split
from sklearn.preprocessing import StandardScaler
from sklearn.metrics import accuracy_score, confusion_matrix, ConfusionMatrixDisplay


def sigmoid(z):
    # Hidden-layer activation: sigma(z) = 1 / (1 + exp(-z)).
    return 1 / (1 + np.exp(-z))


def softmax(z):
    # Output-layer activation: softmax converts raw scores into class probabilities.
    # Subtracting the row maximum keeps the exponential computation numerically stable.
    exp_z = np.exp(z - np.max(z, axis=1, keepdims=True))
    return exp_z / np.sum(exp_z, axis=1, keepdims=True)


def predict(X):
    # Forward propagation, as in Equations (1)-(4):
    # Z1 = XW1 + b1, A1 = sigmoid(Z1), Z2 = A1W2 + b2, A2 = softmax(Z2).
    A1 = sigmoid(X @ W1 + b1)
    A2 = softmax(A1 @ W2 + b2)
    return np.argmax(A2, axis=1)


# Iris dataset: 150 samples, 4 input features, and 3 flower classes.
iris = load_iris()
X = iris.data
y = iris.target

# One-hot encoding gives the label matrix Y used in the cross-entropy formula.
# Example: class 2 becomes [0, 0, 1].
Y = np.eye(3)[y]

# 80% train / 20% test split.
# stratify=y keeps the three Iris classes balanced in both sets.
X_train, X_test, y_train, y_test, Y_train, Y_test = train_test_split(
    X, y, Y, test_size=0.2, random_state=0, stratify=y
)

# Standardization matches the pre-processing.
# The scaler is fitted only on the training data, then reused on the test data.
scaler = StandardScaler()
X_train = scaler.fit_transform(X_train)
X_test = scaler.transform(X_test)

# Network architecture: 4 inputs -> 8 hidden neurons -> 3 output classes.
np.random.seed(0)
W1 = 0.01 * np.random.randn(4, 8)
b1 = np.zeros((1, 8))
W2 = 0.01 * np.random.randn(8, 3)
b2 = np.zeros((1, 3))

# Batch gradient descent settings.
learning_rate = 0.1
epochs = 2000
losses = []

for epoch in range(epochs):
    # Forward propagation on all training samples at once.
    Z1 = X_train @ W1 + b1
    A1 = sigmoid(Z1)
    Z2 = A1 @ W2 + b2
    A2 = softmax(Z2)

    # Categorical cross-entropy loss from Equation (7).
    loss = -np.mean(np.sum(Y_train * np.log(A2 + 1e-9), axis=1))
    losses.append(loss)

    # Backpropagation from Equations (8)-(11).
    # For softmax + cross-entropy, the output error simplifies to A2 - Y.
    dZ2 = A2 - Y_train
    dW2 = X_train.shape[0] ** -1 * A1.T @ dZ2
    db2 = np.mean(dZ2, axis=0, keepdims=True)

    # The sigmoid derivative is sigma(z) * (1 - sigma(z)), written here as A1 * (1 - A1).
    dZ1 = (dZ2 @ W2.T) * A1 * (1 - A1)
    dW1 = X_train.shape[0] ** -1 * X_train.T @ dZ1
    db1 = np.mean(dZ1, axis=0, keepdims=True)

    # Parameter update from Equation (12): theta = theta - eta * gradient.
    W1 = W1 - learning_rate * dW1
    b1 = b1 - learning_rate * db1
    W2 = W2 - learning_rate * dW2
    b2 = b2 - learning_rate * db2

# Accuracy is used to judge how many flowers are classified correctly.
print("Train accuracy:", accuracy_score(y_train, predict(X_train)))
print("Test accuracy:", accuracy_score(y_test, predict(X_test)))

# Training curve: the loss should generally decrease as gradient descent updates the parameters.
plt.figure()
plt.plot(losses)
plt.xlabel("Epoch")
plt.ylabel("Loss")
plt.title("Training loss")
plt.show()

fig, axes = plt.subplots(1, 2, figsize=(10, 4))

# Confusion matrices show which classes are confused with each other.
ConfusionMatrixDisplay(confusion_matrix(y_train, predict(X_train)), display_labels=iris.target_names).plot(ax=axes[0])
axes[0].set_title("Train")

ConfusionMatrixDisplay(confusion_matrix(y_test, predict(X_test)), display_labels=iris.target_names).plot(ax=axes[1])
axes[1].set_title("Test")

plt.tight_layout()
plt.show()

pairs = [(0, 1), (0, 2), (0, 3), (1, 2), (1, 3), (2, 3)]
names = iris.feature_names

fig, axes = plt.subplots(2, 3, figsize=(12, 7))
axes = axes.ravel()

# Decision boundaries are drawn for all six pairs of features, as requested in the lab.
# The two selected features vary on a grid; the other two are fixed at 0 after standardization.
for ax, (i, j) in zip(axes, pairs):
    x_min, x_max = X_train[:, i].min() - 1, X_train[:, i].max() + 1
    y_min, y_max = X_train[:, j].min() - 1, X_train[:, j].max() + 1
    xx, yy = np.meshgrid(np.linspace(x_min, x_max, 100), np.linspace(y_min, y_max, 100))

    grid = np.zeros((xx.size, 4))
    grid[:, i] = xx.ravel()
    grid[:, j] = yy.ravel()
    Z = predict(grid).reshape(xx.shape)

    ax.contourf(xx, yy, Z, alpha=0.3)
    ax.scatter(X_train[:, i], X_train[:, j], c=y_train, edgecolor="k")
    ax.set_xlabel(names[i])
    ax.set_ylabel(names[j])

plt.tight_layout()
plt.show()
