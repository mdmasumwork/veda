import AVFoundation
import PhotosUI
import SwiftData
import SwiftUI

struct DashboardView: View {
    @Environment(\.modelContext) private var modelContext
    @StateObject private var viewModel: DashboardViewModel

    @State private var showLibraryPicker = false
    @State private var showCamera = false

    init(apiKey: String) {
        let context = try! ModelContainer(for: InventoryItem.self).mainContext
        _viewModel = StateObject(
            wrappedValue: DashboardViewModel(
                modelContext: context,
                visionService: VisionService(apiKey: apiKey)
            )
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    uploadCard
                    inventoryCard
                    shoppingGapCard
                }
                .padding()
            }
            .background(Color.nourishCream.ignoresSafeArea())
            .navigationTitle("NourishOS")
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .sheet(isPresented: $showLibraryPicker) {
            PhotoLibraryPicker { image in
                viewModel.addImage(image)
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraCaptureView { image in
                viewModel.addImage(image)
                showCamera = false
            }
        }
        .alert("Analysis issue", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { _ in viewModel.errorMessage = nil })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    private var uploadCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Fridge Vision Engine")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.nourishGraphite)

            Text("Upload up to 3 photos from camera or library.")
                .foregroundStyle(.secondary)

            HStack {
                Button("Camera") { showCamera = true }
                    .buttonStyle(NatureButtonStyle(background: .nourishSage))

                Button("Photo Library") { showLibraryPicker = true }
                    .buttonStyle(NatureButtonStyle(background: .nourishGraphite.opacity(0.85)))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(viewModel.selectedImages.enumerated()), id: \.offset) { _, image in
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 88, height: 88)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                }
            }

            Button {
                Task { await viewModel.analyzeImages() }
            } label: {
                HStack {
                    if viewModel.isAnalyzing { ProgressView() }
                    Text(viewModel.isAnalyzing ? "Analyzing..." : "Analyze Inventory")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(NatureButtonStyle(background: .nourishSage))
            .disabled(viewModel.selectedImages.isEmpty || viewModel.isAnalyzing)
        }
        .padding(20)
        .glassCard()
    }

    private var inventoryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("In-Stock Inventory")
                .font(.headline)
            ForEach(viewModel.detectedItems) { item in
                Text("• \(Int(item.quantity)) \(item.unit) \(item.name.capitalized)")
                    .foregroundStyle(Color.nourishGraphite)
            }
            if viewModel.detectedItems.isEmpty {
                Text("No inventory analyzed yet.")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .animation(.easeInOut(duration: 0.35), value: viewModel.detectedItems)
    }

    private var shoppingGapCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Smart Shopping List")
                .font(.headline)
            ForEach(viewModel.shoppingGaps) { gap in
                Text("Buy \(Int(ceil(gap.missingQuantity))) \(gap.unit) \(gap.ingredient.capitalized)")
                    .foregroundStyle(Color.nourishGraphite)
            }
            if viewModel.shoppingGaps.isEmpty {
                Text("You're stocked for the current weekly plan.")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .animation(.spring(duration: 0.35), value: viewModel.shoppingGaps)
    }
}

private struct PhotoLibraryPicker: UIViewControllerRepresentable {
    var onImagePicked: (UIImage) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onImagePicked: onImagePicked) }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.selectionLimit = 3
        configuration.filter = .images

        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let onImagePicked: (UIImage) -> Void

        init(onImagePicked: @escaping (UIImage) -> Void) {
            self.onImagePicked = onImagePicked
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            for result in results.prefix(3) {
                _ = result.itemProvider.loadObject(ofClass: UIImage.self) { object, _ in
                    guard let image = object as? UIImage else { return }
                    DispatchQueue.main.async {
                        self.onImagePicked(image)
                    }
                }
            }
        }
    }
}

private struct CameraCaptureView: UIViewControllerRepresentable {
    var onImageCaptured: (UIImage) -> Void

    func makeUIViewController(context: Context) -> CameraViewController {
        let vc = CameraViewController()
        vc.onCapture = onImageCaptured
        return vc
    }

    func updateUIViewController(_ uiViewController: CameraViewController, context: Context) {}
}

private final class CameraViewController: UIViewController, AVCapturePhotoCaptureDelegate {
    var onCapture: ((UIImage) -> Void)?

    private let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private var previewLayer: AVCaptureVideoPreviewLayer?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureSession()
        addCaptureButton()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        session.startRunning()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        session.stopRunning()
    }

    private func configureSession() {
        session.beginConfiguration()
        session.sessionPreset = .photo

        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(input),
              session.canAddOutput(output) else {
            return
        }

        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = view.bounds
        view.layer.addSublayer(preview)
        previewLayer = preview
    }

    private func addCaptureButton() {
        let button = UIButton(type: .system)
        button.setTitle("Capture", for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor(Color.nourishSage)
        button.layer.cornerRadius = 24
        button.titleLabel?.font = .boldSystemFont(ofSize: 18)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(capturePhoto), for: .touchUpInside)

        view.addSubview(button)
        NSLayoutConstraint.activate([
            button.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
            button.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            button.widthAnchor.constraint(equalToConstant: 160),
            button.heightAnchor.constraint(equalToConstant: 48)
        ])
    }

    @objc
    private func capturePhoto() {
        let settings = AVCapturePhotoSettings()
        output.capturePhoto(with: settings, delegate: self)
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil,
              let data = photo.fileDataRepresentation(),
              let image = UIImage(data: data) else {
            return
        }
        onCapture?(image)
    }
}

private struct NatureButtonStyle: ButtonStyle {
    let background: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .background(background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.2), value: configuration.isPressed)
    }
}

private extension View {
    func glassCard() -> some View {
        self
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .stroke(.white.opacity(0.35), lineWidth: 1)
            )
    }
}

private extension Color {
    static let nourishSage = Color(red: 135 / 255, green: 169 / 255, blue: 107 / 255)
    static let nourishCream = Color(red: 245 / 255, green: 245 / 255, blue: 220 / 255)
    static let nourishGraphite = Color(red: 47 / 255, green: 47 / 255, blue: 47 / 255)
}
