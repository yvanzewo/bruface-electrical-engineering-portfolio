close all; clc; clear

%Construct a multisine in frequency domain with N = 500 samples, with the
%first K = 60 bins excited  with the following phases 
%Random phase; Schroeder phase; linear phase and constant phase

%Parameter 

N = 500; % Total samples
K = 60; % First Bins to excite
k = (1:K); % excited bins axis
% Different types of phase
% Phase matrix: row 1: random phase, row 2: Schroeder phase; row 3: Linear
% phase, row 4: constant phase
phase_matrix = zeros(4,N);
phase_matrix(1,(1:K)) = rand(1,K)*2*pi; % random phase
phase_matrix(2,(1:K)) = (k.*(k+1).*pi)/K;% Schroeder phase
phase_matrix(3,(1:K)) = k.*pi; % linear phase
phase_matrix(4,(1:K)) = 0*pi; % constant phase in radian
% in one line: Phase_matrix = [rand(1,K)*2*pi; (k.*(k+1).*pi)/K; k.*pi; 0.5*pi*ones(1,K)];

% Construct the multisine signal in frequency domain
% multisine_matrix: row 1 with: random phase, row 2 with : Schroeder phase; row 3 with: Linear
% phase, row 4 with: constant phase
X_k = zeros(4, N);
Ak = 1;
X_k(:,(2:K+1)) = (Ak/2)*exp(1j.*phase_matrix(:,(1:K))); % 2:K+1 to avoid to excite 0 which is the DC 

% Generate the time domain signal by applying the inverse FFT
x_n = 2*N*ifft(X_k, N, 2); % argument 2 Returns the inverse FFT of each row

% Compute RMS of each signal
rms_values = zeros (4,1);
rms_values = sqrt(mean(abs(x_n).^2, 2)); % Compute RMS for each row of the time domain signal
% Compute the abs max of each signal
max_values = zeros(4,1);
max_values = max(abs(x_n), [], 2); % Compute the absolute maximum for each signal
% Compute the crest factor: CF
CF = zeros(4,1);
CF = max_values ./ rms_values; % Compute the crest factor for each signal

% time (samples) and frequency axis in bin

n = (0:N-1); % time axis in sample
f_bin = (0:N-1); % frequency axis in bin 
%f_bin = (-N/2:N/2-1);
% Plot the time domain signals for each phase type
figure;
% with random phase
subplot(4, 1, 1);
plot(n, x_n(1,:));
title(['Random Phase Signal with crest factor =' num2str(CF(1))]);
xlabel('Samples');
ylabel('x(n)');


%with Schroeder phase
subplot(4, 1, 2);
plot(n, x_n(2, :));
title(['Schroeder Phase Signal with crest factor  =' num2str(CF(2))]);
xlabel('Samples');
ylabel('x(n)');


%with Linear phase
subplot(4, 1, 3);
plot(n, x_n(3, :));
title(['Linear Phase Signal with crest factor  =' num2str(CF(3))]);
xlabel('Samples');
ylabel('x(n)');

%with constant phase
subplot(4, 1, 4);
plot(n, x_n(4, :));
title(['Constant Phase Signal with crest factor  =' num2str(CF(4))]);
xlabel('Samples');
ylabel('x(n)');

% plot multisine in frequency domain 
% Plot the magnitude of the multisine in frequency domain

figure;
%plot with random phase
subplot(2, 1, 1);
stem(f_bin, abs(fft(x_n(1,:))));
title([' |X(k) of Random Phase with crest factor =' num2str(CF(1))]');
xlabel('Frequency Bins');
ylabel('|X_k|');
subplot(2,1,2)
stem(f_bin, angle(X_k(1,:)));
xlabel('Frequency Bins');
ylabel('< X_k');

%plot with schroedeer phase
figure
subplot(2, 1, 1);
stem(f_bin, abs(X_k(2,:)));
title([' |X(k)| of schroedeer phase with crest factor =' num2str(CF(2))]');
xlabel('Frequency Bins');
ylabel('|X_k|');
subplot(2,1,2)
stem(f_bin, angle(X_k(2,:)));
xlabel('Frequency Bins');
ylabel('< X_k');

% Plot the phase of the multisine in frequency domain
figure;
% Plot with linear phase
subplot(2, 1, 1);
stem(f_bin, abs(X_k(3,:)));
title([' |X(k)| of Linear Phase with crest factor =' num2str(CF(3))]);
xlabel('Frequency Bins');
ylabel('|X(k)|');
subplot(2, 1, 2);
stem(f_bin, angle(X_k(3,:)));
xlabel('Frequency Bins');
ylabel('< X_k');

% Plot with constant phase
figure;
subplot(2, 1, 1);
stem(f_bin, abs(X_k(4,:)));
title([' |X(k)| of constant Phase with crest factor =' num2str(CF(4))]);
xlabel('Frequency Bins');
ylabel('|X(k)|');
subplot(2, 1, 2);
stem(f_bin, angle(X_k(4,:)));
xlabel('Frequency Bins');
ylabel('< X_k');